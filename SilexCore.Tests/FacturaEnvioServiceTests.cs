using Karin.InvoicingService.Client.Dtos;
using Karin.InvoicingService.Client.Enums;
using Karin.InvoicingService.Client.Interface;
using Moq;
using SilexCore.Domain.Dtos;
using SilexCore.Domain.Exceptions;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;
using SilexCore.Infrastructure.Services;
using SilexCore.Tests.TestHelpers;

namespace SilexCore.Tests;

// NOTA: estos casos cubren el comportamiento previo a la idempotencia de
// EnviarFacturaAsync (ver plan de "archivar PDF/XML al enviar" -- Fase 6
// agrega los casos de HaciendaOmitida/PdfGenerado/NotificacionEnviada:
// ya aceptado no vuelve a llamar a InvoicingService, PDF ya en disco no se
// regenera, ya notificado sin forzar no reenvía, falla de PDF/correo no
// relanza). El histórico por defecto simula una factura Pendiente-nunca-
// enviada (EstadoEnvio=0, EstadoHacienda=0), que es el escenario que estos
// tests ya ejercitaban.
public class FacturaEnvioServiceTests
{
    private readonly Mock<IInvoicingServiceClient> _invoicingClient = new();
    private readonly Mock<IFacturaRepository> _facturaRepo = new();
    private readonly Mock<IFacturaArchivoService> _facturaArchivoService = new();
    private readonly Mock<IFacturaNotificacionService> _facturaNotificacionService = new();
    private readonly FacturaEnvioService _service;

    public FacturaEnvioServiceTests()
    {
        _service = new FacturaEnvioService(_invoicingClient.Object, _facturaRepo.Object, _facturaArchivoService.Object, _facturaNotificacionService.Object);
        _facturaRepo
            .Setup(r => r.GuardarHistoricoFacturaAsync(It.IsAny<int>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<int>(), It.IsAny<int>()))
            .ReturnsAsync((1, "ok"));
        _facturaRepo
            .Setup(r => r.ObtenerHistoricoFacturaPorIdAsync(It.IsAny<int>()))
            .ReturnsAsync(new HistoricoFacturaDto { IdEntidad = 1, IdCliente = 1, EstadoEnvio = 0, EstadoHacienda = 0 });
    }

    private void SetupRespuesta(ComprobanteResponse contenido) =>
        _invoicingClient
            .Setup(c => c.EnviarComprobanteAsync(TipoComprobante.Factura, It.IsAny<ComprobanteRequest>()))
            .ReturnsAsync(RefitResponseFactory.Ok(contenido));

    [Fact]
    public async Task EnviarFacturaAsync_CuandoInvoicingServiceFalla_Lanza()
    {
        _invoicingClient
            .Setup(c => c.EnviarComprobanteAsync(TipoComprobante.Factura, It.IsAny<ComprobanteRequest>()))
            .ReturnsAsync(RefitResponseFactory.Fallo<ComprobanteResponse>());

        await Assert.ThrowsAsync<ErrorExternoException>(() => _service.EnviarFacturaAsync(1));
    }

    [Theory]
    [InlineData("aceptado", 1)]
    [InlineData("ACEPTADO", 1)] // MapearEstadoHacienda normaliza mayúsculas
    [InlineData(" aceptado ", 1)] // y espacios
    [InlineData("rechazado", 3)]
    [InlineData("procesando", 2)] // cualquier otro valor -> "Pendiente" (2)
    [InlineData("ErrorEnvio", 2)]
    public async Task EnviarFacturaAsync_MapeaElEstadoDeHaciendaAlCodigoEsperado(string estado, int estadoHaciendaEsperado)
    {
        SetupRespuesta(new ComprobanteResponse { Estado = estado, Clave = "clave-1", Consecutivo = "c-1" });

        await _service.EnviarFacturaAsync(10);

        _facturaRepo.Verify(r => r.GuardarHistoricoFacturaAsync(10, "clave-1", It.IsAny<string>(), string.Empty, It.IsAny<string>(), It.IsAny<int>(), estadoHaciendaEsperado), Times.Once);
    }

    [Fact]
    public async Task EnviarFacturaAsync_CuandoElEstadoEsErrorEnvio_GuardaEstadoEnvioEnCero()
    {
        SetupRespuesta(new ComprobanteResponse { Estado = "ErrorEnvio" });

        await _service.EnviarFacturaAsync(10);

        _facturaRepo.Verify(r => r.GuardarHistoricoFacturaAsync(10, It.IsAny<string>(), It.IsAny<string>(), string.Empty, It.IsAny<string>(), 0, It.IsAny<int>()), Times.Once);
    }

    [Fact]
    public async Task EnviarFacturaAsync_CuandoElEstadoNoEsErrorEnvio_GuardaEstadoEnvioEnUno()
    {
        SetupRespuesta(new ComprobanteResponse { Estado = "aceptado" });

        await _service.EnviarFacturaAsync(10);

        _facturaRepo.Verify(r => r.GuardarHistoricoFacturaAsync(10, It.IsAny<string>(), It.IsAny<string>(), string.Empty, It.IsAny<string>(), 1, It.IsAny<int>()), Times.Once);
    }

    [Fact]
    public async Task EnviarFacturaAsync_CuandoNoSePuedeGuardarElHistorico_Lanza()
    {
        SetupRespuesta(new ComprobanteResponse { Estado = "aceptado" });
        _facturaRepo
            .Setup(r => r.GuardarHistoricoFacturaAsync(It.IsAny<int>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<int>(), It.IsAny<int>()))
            .ReturnsAsync((0, "Error de base de datos"));

        await Assert.ThrowsAsync<InvalidOperationException>(() => _service.EnviarFacturaAsync(10));
    }

    [Fact]
    public async Task EnviarFacturaAsync_DevuelveLosDatosDelComprobanteRecibido()
    {
        SetupRespuesta(new ComprobanteResponse
        {
            Estado = "aceptado",
            Clave = "50601...",
            Consecutivo = "00100001010000000001",
            Mensaje = "Comprobante aceptado"
        });

        var resultado = await _service.EnviarFacturaAsync(10);

        Assert.Equal("50601...", resultado.Clave);
        Assert.Equal("00100001010000000001", resultado.Consecutivo);
        Assert.Equal("aceptado", resultado.Estado);
        Assert.Equal("Comprobante aceptado", resultado.Mensaje);
    }

    // Un documento enviado que Hacienda todavia no resolvio ("procesando") no se
    // reenvia -- reenviar acuñaria un consecutivo/Clave nuevo. Se consulta el
    // estado y se registra sobre la misma fila.
    private void SetupHistoricoEnProceso(params int[] estadosHaciendaSucesivos)
    {
        var secuencia = _facturaRepo.SetupSequence(r => r.ObtenerHistoricoFacturaPorIdAsync(It.IsAny<int>()));
        foreach (var estado in estadosHaciendaSucesivos)
            secuencia = secuencia.ReturnsAsync(new HistoricoFacturaDto { EstadoEnvio = 1, EstadoHacienda = estado });
    }

    private void SetupConsulta(ComprobanteResponse contenido) =>
        _invoicingClient
            .Setup(c => c.ValidarEstadoAsync(TipoComprobante.Factura, It.IsAny<int>()))
            .ReturnsAsync(RefitResponseFactory.Ok(contenido));

    [Fact]
    public async Task EnviarFacturaAsync_CuandoYaEstabaProcesandoYAhoraAceptado_ConsultaSinReenviarYRegistraElEstado()
    {
        SetupHistoricoEnProceso(2, 1);
        SetupConsulta(new ComprobanteResponse { Estado = "aceptado", Clave = "clave-1", Consecutivo = "c-1", RutaRespuesta = "resp.xml" });

        var resultado = await _service.EnviarFacturaAsync(10);

        _invoicingClient.Verify(x => x.EnviarComprobanteAsync(It.IsAny<TipoComprobante>(), It.IsAny<ComprobanteRequest>()), Times.Never);
        _facturaRepo.Verify(r => r.ActualizarEstadoHaciendaHistoricoFacturaAsync(10, 1, "resp.xml"), Times.Once);
        _facturaRepo.Verify(r => r.GuardarHistoricoFacturaAsync(It.IsAny<int>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<int>(), It.IsAny<int>()), Times.Never);
        _facturaArchivoService.Verify(a => a.AsegurarPdfArchivadoAsync(10), Times.Once);
        Assert.False(resultado.HaciendaOmitida);
    }

    [Fact]
    public async Task EnviarFacturaAsync_CuandoSigueProcesando_NoReenviaNiGeneraPdfNiTocaElHistorico()
    {
        SetupHistoricoEnProceso(2, 2);
        SetupConsulta(new ComprobanteResponse { Estado = "procesando", Clave = "clave-1", Consecutivo = "c-1" });

        var resultado = await _service.EnviarFacturaAsync(10);

        _invoicingClient.Verify(x => x.EnviarComprobanteAsync(It.IsAny<TipoComprobante>(), It.IsAny<ComprobanteRequest>()), Times.Never);
        _facturaRepo.Verify(r => r.ActualizarEstadoHaciendaHistoricoFacturaAsync(It.IsAny<int>(), It.IsAny<int>(), It.IsAny<string>()), Times.Never);
        _facturaArchivoService.Verify(a => a.AsegurarPdfArchivadoAsync(It.IsAny<int>()), Times.Never);
        Assert.False(resultado.PdfGenerado);
        Assert.Contains("procesando", resultado.Mensaje);
    }

    [Fact]
    public async Task EnviarFacturaAsync_CuandoYaEstabaProcesandoYAhoraRechazado_RegistraElRechazoSinReenviar()
    {
        SetupHistoricoEnProceso(2, 3);
        SetupConsulta(new ComprobanteResponse { Estado = "rechazado", Clave = "clave-1", Consecutivo = "c-1", RutaRespuesta = "resp.xml" });

        var resultado = await _service.EnviarFacturaAsync(10);

        _invoicingClient.Verify(x => x.EnviarComprobanteAsync(It.IsAny<TipoComprobante>(), It.IsAny<ComprobanteRequest>()), Times.Never);
        _facturaRepo.Verify(r => r.ActualizarEstadoHaciendaHistoricoFacturaAsync(10, 3, "resp.xml"), Times.Once);
        Assert.False(resultado.PdfGenerado);
    }

    [Fact]
    public async Task EnviarFacturaAsync_CuandoLaConsultaDeEstadoFalla_LanzaSinReenviar()
    {
        SetupHistoricoEnProceso(2);
        _invoicingClient
            .Setup(c => c.ValidarEstadoAsync(TipoComprobante.Factura, It.IsAny<int>()))
            .ReturnsAsync(RefitResponseFactory.Fallo<ComprobanteResponse>());

        await Assert.ThrowsAsync<ErrorExternoException>(() => _service.EnviarFacturaAsync(10));

        _invoicingClient.Verify(x => x.EnviarComprobanteAsync(It.IsAny<TipoComprobante>(), It.IsAny<ComprobanteRequest>()), Times.Never);
    }
}
