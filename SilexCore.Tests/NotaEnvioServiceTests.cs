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
// simula una nota Pendiente-nunca-enviada (EstadoEnvio=0, EstadoHacienda=0), que
// es el escenario que estos tests ya ejercitaban antes del guardia de idempotencia.
public class NotaEnvioServiceTests
{
    private readonly Mock<IInvoicingServiceClient> _invoicingClient = new();
    private readonly Mock<INotaRepository> _notaRepo = new();
    private readonly Mock<INotaArchivoService> _notaArchivoService = new();
    private readonly Mock<INotaNotificacionService> _notaNotificacionService = new();
    private readonly NotaEnvioService _service;

    public NotaEnvioServiceTests()
    {
        _service = new NotaEnvioService(_invoicingClient.Object, _notaRepo.Object, _notaArchivoService.Object, _notaNotificacionService.Object);
        _notaRepo
            .Setup(r => r.GuardarHistoricoNotaAsync(It.IsAny<int>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<int>(), It.IsAny<int>()))
            .ReturnsAsync((1, "ok"));
        _notaRepo
            .Setup(r => r.ObtenerHistoricoNotaPorIdAsync(It.IsAny<int>()))
            .ReturnsAsync(new HistoricoNotaDto { EstadoEnvio = 0, EstadoHacienda = 0 });
    }

    [Fact]
    public async Task EnviarNotaAsync_UsaElTipoNotaCreditoAlLlamarAInvoicingService()
    {
        _invoicingClient
            .Setup(c => c.EnviarComprobanteAsync(TipoComprobante.NotaCredito, It.IsAny<ComprobanteRequest>()))
            .ReturnsAsync(RefitResponseFactory.Ok(new ComprobanteResponse { Estado = "aceptado", Clave = "clave-nota" }));

        await _service.EnviarNotaAsync(idNota: 5);

        _invoicingClient.Verify(c => c.EnviarComprobanteAsync(TipoComprobante.NotaCredito,
            It.Is<ComprobanteRequest>(r => r.IdDocumento == 5 && r.NuevoConsecutivo)), Times.Once);
    }

    [Fact]
    public async Task EnviarNotaAsync_CuandoInvoicingServiceFalla_Lanza()
    {
        _invoicingClient
            .Setup(c => c.EnviarComprobanteAsync(TipoComprobante.NotaCredito, It.IsAny<ComprobanteRequest>()))
            .ReturnsAsync(RefitResponseFactory.Fallo<ComprobanteResponse>());

        await Assert.ThrowsAsync<ErrorExternoException>(() => _service.EnviarNotaAsync(5));
    }

    [Theory]
    [InlineData("aceptado", 1)]
    [InlineData("rechazado", 3)]
    [InlineData("procesando", 2)]
    public async Task EnviarNotaAsync_MapeaElEstadoDeHaciendaAlCodigoEsperado(string estado, int estadoHaciendaEsperado)
    {
        _invoicingClient
            .Setup(c => c.EnviarComprobanteAsync(TipoComprobante.NotaCredito, It.IsAny<ComprobanteRequest>()))
            .ReturnsAsync(RefitResponseFactory.Ok(new ComprobanteResponse { Estado = estado, Clave = "clave-nota" }));

        await _service.EnviarNotaAsync(5);

        _notaRepo.Verify(r => r.GuardarHistoricoNotaAsync(5, "clave-nota", It.IsAny<string>(), string.Empty, It.IsAny<string>(), It.IsAny<int>(), estadoHaciendaEsperado), Times.Once);
    }

    [Fact]
    public async Task EnviarNotaAsync_CuandoNoSePuedeGuardarElHistorico_Lanza()
    {
        _invoicingClient
            .Setup(c => c.EnviarComprobanteAsync(TipoComprobante.NotaCredito, It.IsAny<ComprobanteRequest>()))
            .ReturnsAsync(RefitResponseFactory.Ok(new ComprobanteResponse { Estado = "aceptado" }));
        _notaRepo
            .Setup(r => r.GuardarHistoricoNotaAsync(It.IsAny<int>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<int>(), It.IsAny<int>()))
            .ReturnsAsync((0, "Error de base de datos"));

        await Assert.ThrowsAsync<InvalidOperationException>(() => _service.EnviarNotaAsync(5));
    }

    // Un documento enviado que Hacienda todavia no resolvio ("procesando") no se
    // reenvia -- reenviar acuñaria un consecutivo/Clave nuevo. Se consulta el
    // estado y se registra sobre la misma fila.
    private void SetupHistoricoEnProceso(params int[] estadosHaciendaSucesivos)
    {
        var secuencia = _notaRepo.SetupSequence(r => r.ObtenerHistoricoNotaPorIdAsync(It.IsAny<int>()));
        foreach (var estado in estadosHaciendaSucesivos)
            secuencia = secuencia.ReturnsAsync(new HistoricoNotaDto { EstadoEnvio = 1, EstadoHacienda = estado });
    }

    private void SetupConsulta(ComprobanteResponse contenido) =>
        _invoicingClient
            .Setup(c => c.ValidarEstadoAsync(TipoComprobante.NotaCredito, It.IsAny<int>()))
            .ReturnsAsync(RefitResponseFactory.Ok(contenido));

    [Fact]
    public async Task EnviarNotaAsync_CuandoYaEstabaProcesandoYAhoraAceptado_ConsultaSinReenviarYRegistraElEstado()
    {
        SetupHistoricoEnProceso(2, 1);
        SetupConsulta(new ComprobanteResponse { Estado = "aceptado", Clave = "clave-1", Consecutivo = "c-1", RutaRespuesta = "resp.xml" });

        var resultado = await _service.EnviarNotaAsync(10);

        _invoicingClient.Verify(x => x.EnviarComprobanteAsync(It.IsAny<TipoComprobante>(), It.IsAny<ComprobanteRequest>()), Times.Never);
        _notaRepo.Verify(r => r.ActualizarEstadoHaciendaHistoricoNotaAsync(10, 1, "resp.xml"), Times.Once);
        _notaRepo.Verify(r => r.GuardarHistoricoNotaAsync(It.IsAny<int>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<int>(), It.IsAny<int>()), Times.Never);
        _notaArchivoService.Verify(a => a.AsegurarPdfArchivadoAsync(10), Times.Once);
        Assert.False(resultado.HaciendaOmitida);
    }

    [Fact]
    public async Task EnviarNotaAsync_CuandoSigueProcesando_NoReenviaNiGeneraPdfNiTocaElHistorico()
    {
        SetupHistoricoEnProceso(2, 2);
        SetupConsulta(new ComprobanteResponse { Estado = "procesando", Clave = "clave-1", Consecutivo = "c-1" });

        var resultado = await _service.EnviarNotaAsync(10);

        _invoicingClient.Verify(x => x.EnviarComprobanteAsync(It.IsAny<TipoComprobante>(), It.IsAny<ComprobanteRequest>()), Times.Never);
        _notaRepo.Verify(r => r.ActualizarEstadoHaciendaHistoricoNotaAsync(It.IsAny<int>(), It.IsAny<int>(), It.IsAny<string>()), Times.Never);
        _notaArchivoService.Verify(a => a.AsegurarPdfArchivadoAsync(It.IsAny<int>()), Times.Never);
        Assert.False(resultado.PdfGenerado);
        Assert.Contains("procesando", resultado.Mensaje);
    }

    [Fact]
    public async Task EnviarNotaAsync_CuandoYaEstabaProcesandoYAhoraRechazado_RegistraElRechazoSinReenviar()
    {
        SetupHistoricoEnProceso(2, 3);
        SetupConsulta(new ComprobanteResponse { Estado = "rechazado", Clave = "clave-1", Consecutivo = "c-1", RutaRespuesta = "resp.xml" });

        var resultado = await _service.EnviarNotaAsync(10);

        _invoicingClient.Verify(x => x.EnviarComprobanteAsync(It.IsAny<TipoComprobante>(), It.IsAny<ComprobanteRequest>()), Times.Never);
        _notaRepo.Verify(r => r.ActualizarEstadoHaciendaHistoricoNotaAsync(10, 3, "resp.xml"), Times.Once);
        Assert.False(resultado.PdfGenerado);
    }

    [Fact]
    public async Task EnviarNotaAsync_CuandoLaConsultaDeEstadoFalla_LanzaSinReenviar()
    {
        SetupHistoricoEnProceso(2);
        _invoicingClient
            .Setup(c => c.ValidarEstadoAsync(TipoComprobante.NotaCredito, It.IsAny<int>()))
            .ReturnsAsync(RefitResponseFactory.Fallo<ComprobanteResponse>());

        await Assert.ThrowsAsync<ErrorExternoException>(() => _service.EnviarNotaAsync(10));

        _invoicingClient.Verify(x => x.EnviarComprobanteAsync(It.IsAny<TipoComprobante>(), It.IsAny<ComprobanteRequest>()), Times.Never);
    }
}
