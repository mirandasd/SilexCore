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

// NOTA: mismo criterio que FacturaEnvioServiceTests -- el histórico por defecto
// simula una recepción Pendiente-nunca-enviada (EstadoEnvio=0, EstadoHacienda=0).
public class RecepcionEnvioServiceTests
{
    private readonly Mock<IInvoicingServiceClient> _invoicingClient = new();
    private readonly Mock<IRecepcionRepository> _recepcionRepo = new();
    private readonly Mock<IRecepcionArchivoService> _recepcionArchivoService = new();
    private readonly Mock<IRecepcionNotificacionService> _recepcionNotificacionService = new();
    private readonly RecepcionEnvioService _service;

    public RecepcionEnvioServiceTests()
    {
        _service = new RecepcionEnvioService(_invoicingClient.Object, _recepcionRepo.Object, _recepcionArchivoService.Object, _recepcionNotificacionService.Object);
        _recepcionRepo
            .Setup(r => r.GuardarHistoricoRecepcionAsync(It.IsAny<int>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<int>(), It.IsAny<int>()))
            .ReturnsAsync((1, "ok"));
        _recepcionRepo
            .Setup(r => r.ObtenerHistoricoRecepcionPorIdAsync(It.IsAny<int>()))
            .ReturnsAsync(new HistoricoRecepcionDto { EstadoEnvio = 0, EstadoHacienda = 0 });
    }

    [Fact]
    public async Task EnviarRecepcionAsync_UsaElTipoMensajeReceptor()
    {
        _invoicingClient
            .Setup(c => c.EnviarComprobanteAsync(TipoComprobante.MensajeReceptor, It.IsAny<ComprobanteRequest>()))
            .ReturnsAsync(RefitResponseFactory.Ok(new ComprobanteResponse { Estado = "aceptado", Consecutivo = "consec-1" }));

        await _service.EnviarRecepcionAsync(7);

        _invoicingClient.Verify(c => c.EnviarComprobanteAsync(TipoComprobante.MensajeReceptor,
            It.Is<ComprobanteRequest>(r => r.IdDocumento == 7)), Times.Once);
    }

    [Fact]
    public async Task EnviarRecepcionAsync_GuardaElConsecutivoEnElHistorico_NoLaClave()
    {
        // A diferencia de Factura/Nota: el histórico de Recepción identifica el
        // documento por Consecutivo (el mensaje receptor propio), no por la Clave
        // (que es la del documento del emisor que se está confirmando).
        _invoicingClient
            .Setup(c => c.EnviarComprobanteAsync(TipoComprobante.MensajeReceptor, It.IsAny<ComprobanteRequest>()))
            .ReturnsAsync(RefitResponseFactory.Ok(new ComprobanteResponse { Estado = "aceptado", Clave = "clave-del-emisor", Consecutivo = "consec-propio" }));

        await _service.EnviarRecepcionAsync(7);

        _recepcionRepo.Verify(r => r.GuardarHistoricoRecepcionAsync(7, "consec-propio", It.IsAny<string>(), string.Empty, It.IsAny<string>(), It.IsAny<int>(), It.IsAny<int>()), Times.Once);
        _recepcionRepo.Verify(r => r.GuardarHistoricoRecepcionAsync(7, "clave-del-emisor", It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<int>(), It.IsAny<int>()), Times.Never);
    }

    [Fact]
    public async Task EnviarRecepcionAsync_CuandoInvoicingServiceFalla_Lanza()
    {
        _invoicingClient
            .Setup(c => c.EnviarComprobanteAsync(TipoComprobante.MensajeReceptor, It.IsAny<ComprobanteRequest>()))
            .ReturnsAsync(RefitResponseFactory.Fallo<ComprobanteResponse>());

        await Assert.ThrowsAsync<ErrorExternoException>(() => _service.EnviarRecepcionAsync(7));
    }

    [Fact]
    public async Task EnviarRecepcionAsync_CuandoNoSePuedeGuardarElHistorico_Lanza()
    {
        _invoicingClient
            .Setup(c => c.EnviarComprobanteAsync(TipoComprobante.MensajeReceptor, It.IsAny<ComprobanteRequest>()))
            .ReturnsAsync(RefitResponseFactory.Ok(new ComprobanteResponse { Estado = "aceptado" }));
        _recepcionRepo
            .Setup(r => r.GuardarHistoricoRecepcionAsync(It.IsAny<int>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<int>(), It.IsAny<int>()))
            .ReturnsAsync((0, "Error de base de datos"));

        await Assert.ThrowsAsync<InvalidOperationException>(() => _service.EnviarRecepcionAsync(7));
    }

    // Un documento enviado que Hacienda todavia no resolvio ("procesando") no se
    // reenvia -- reenviar acuñaria un consecutivo/Clave nuevo. Se consulta el
    // estado y se registra sobre la misma fila.
    private void SetupHistoricoEnProceso(params int[] estadosHaciendaSucesivos)
    {
        var secuencia = _recepcionRepo.SetupSequence(r => r.ObtenerHistoricoRecepcionPorIdAsync(It.IsAny<int>()));
        foreach (var estado in estadosHaciendaSucesivos)
            secuencia = secuencia.ReturnsAsync(new HistoricoRecepcionDto { EstadoEnvio = 1, EstadoHacienda = estado });
    }

    private void SetupConsulta(ComprobanteResponse contenido) =>
        _invoicingClient
            .Setup(c => c.ValidarEstadoAsync(TipoComprobante.MensajeReceptor, It.IsAny<int>()))
            .ReturnsAsync(RefitResponseFactory.Ok(contenido));

    [Fact]
    public async Task EnviarRecepcionAsync_CuandoYaEstabaProcesandoYAhoraAceptado_ConsultaSinReenviarYRegistraElEstado()
    {
        SetupHistoricoEnProceso(2, 1);
        SetupConsulta(new ComprobanteResponse { Estado = "aceptado", Clave = "clave-1", Consecutivo = "c-1", RutaRespuesta = "resp.xml" });

        var resultado = await _service.EnviarRecepcionAsync(10);

        _invoicingClient.Verify(x => x.EnviarComprobanteAsync(It.IsAny<TipoComprobante>(), It.IsAny<ComprobanteRequest>()), Times.Never);
        _recepcionRepo.Verify(r => r.ActualizarEstadoHaciendaHistoricoRecepcionAsync(10, 1, "resp.xml"), Times.Once);
        _recepcionRepo.Verify(r => r.GuardarHistoricoRecepcionAsync(It.IsAny<int>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<int>(), It.IsAny<int>()), Times.Never);
        _recepcionArchivoService.Verify(a => a.AsegurarPdfArchivadoAsync(10), Times.Once);
        Assert.False(resultado.HaciendaOmitida);
    }

    [Fact]
    public async Task EnviarRecepcionAsync_CuandoSigueProcesando_NoReenviaNiGeneraPdfNiTocaElHistorico()
    {
        SetupHistoricoEnProceso(2, 2);
        SetupConsulta(new ComprobanteResponse { Estado = "procesando", Clave = "clave-1", Consecutivo = "c-1" });

        var resultado = await _service.EnviarRecepcionAsync(10);

        _invoicingClient.Verify(x => x.EnviarComprobanteAsync(It.IsAny<TipoComprobante>(), It.IsAny<ComprobanteRequest>()), Times.Never);
        _recepcionRepo.Verify(r => r.ActualizarEstadoHaciendaHistoricoRecepcionAsync(It.IsAny<int>(), It.IsAny<int>(), It.IsAny<string>()), Times.Never);
        _recepcionArchivoService.Verify(a => a.AsegurarPdfArchivadoAsync(It.IsAny<int>()), Times.Never);
        Assert.False(resultado.PdfGenerado);
        Assert.Contains("procesando", resultado.Mensaje);
    }

    [Fact]
    public async Task EnviarRecepcionAsync_CuandoYaEstabaProcesandoYAhoraRechazado_RegistraElRechazoSinReenviar()
    {
        SetupHistoricoEnProceso(2, 3);
        SetupConsulta(new ComprobanteResponse { Estado = "rechazado", Clave = "clave-1", Consecutivo = "c-1", RutaRespuesta = "resp.xml" });

        var resultado = await _service.EnviarRecepcionAsync(10);

        _invoicingClient.Verify(x => x.EnviarComprobanteAsync(It.IsAny<TipoComprobante>(), It.IsAny<ComprobanteRequest>()), Times.Never);
        _recepcionRepo.Verify(r => r.ActualizarEstadoHaciendaHistoricoRecepcionAsync(10, 3, "resp.xml"), Times.Once);
        Assert.False(resultado.PdfGenerado);
    }

    [Fact]
    public async Task EnviarRecepcionAsync_CuandoLaConsultaDeEstadoFalla_LanzaSinReenviar()
    {
        SetupHistoricoEnProceso(2);
        _invoicingClient
            .Setup(c => c.ValidarEstadoAsync(TipoComprobante.MensajeReceptor, It.IsAny<int>()))
            .ReturnsAsync(RefitResponseFactory.Fallo<ComprobanteResponse>());

        await Assert.ThrowsAsync<ErrorExternoException>(() => _service.EnviarRecepcionAsync(10));

        _invoicingClient.Verify(x => x.EnviarComprobanteAsync(It.IsAny<TipoComprobante>(), It.IsAny<ComprobanteRequest>()), Times.Never);
    }
}
