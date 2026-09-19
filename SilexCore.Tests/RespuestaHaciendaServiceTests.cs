using System.Text;
using Moq;
using SilexCore.Domain.Dtos;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;
using SilexCore.Infrastructure.Services;

namespace SilexCore.Tests;

public class RespuestaHaciendaServiceTests
{
    private readonly Mock<IFacturaRepository> _facturaRepo = new();
    private readonly Mock<INotaRepository> _notaRepo = new();
    private readonly Mock<IRecepcionRepository> _recepcionRepo = new();
    private readonly Mock<IArchivoDocumentoService> _archivos = new();
    private readonly RespuestaHaciendaService _service;

    private const string Ruta = "C:/xampp/htdocs/DocumentosXml/Kerlin/Respuesta/Factura/abril-2025/Respuesta_1.xml";

    public RespuestaHaciendaServiceTests()
    {
        _service = new RespuestaHaciendaService(_facturaRepo.Object, _notaRepo.Object, _recepcionRepo.Object, _archivos.Object);
    }

    // Igual que los archivos reales de Hacienda: con BOM, namespace v4.4 y firma al final.
    private static byte[] XmlHacienda(string mensaje, string estado, string? detalle)
    {
        var detalleXml = detalle is null ? string.Empty : $"<DetalleMensaje>{detalle}</DetalleMensaje>";
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" +
                  "<MensajeHacienda xmlns=\"https://cdn.comprobanteselectronicos.go.cr/xml-schemas/v4.4/mensajeHacienda\">" +
                  "<Clave>50621042500011028044300100001010000001770100000001</Clave><NombreEmisor>DESCONOCIDO</NombreEmisor>" +
                  $"<Mensaje>{mensaje}</Mensaje><EstadoMensaje>{estado}</EstadoMensaje>{detalleXml}" +
                  "<ds:Signature xmlns:ds=\"http://www.w3.org/2000/09/xmldsig#\"><ds:SignedInfo/></ds:Signature></MensajeHacienda>";
        return [.. Encoding.UTF8.GetPreamble(), .. Encoding.UTF8.GetBytes(xml)];
    }

    private void SetupArchivo(byte[] contenido)
    {
        _archivos.Setup(a => a.Existe(Ruta)).Returns(true);
        _archivos.Setup(a => a.LeerAsync(Ruta)).ReturnsAsync(contenido);
    }

    private void SetupFactura(int estadoEnvio, int estadoHacienda, string? ruta = Ruta) =>
        _facturaRepo.Setup(r => r.ObtenerHistoricoFacturaPorIdAsync(1))
            .ReturnsAsync(new HistoricoFacturaDto { EstadoEnvio = estadoEnvio, EstadoHacienda = estadoHacienda, Clave = "clave-bd", DocumentoRespuesta = ruta });

    [Fact]
    public async Task Factura_SinEnviar_ExplicaQueTodaviaNoSeEnvio()
    {
        SetupFactura(estadoEnvio: 0, estadoHacienda: 0, ruta: null);

        var r = await _service.ObtenerFacturaAsync(1);

        Assert.False(r.Disponible);
        Assert.Equal("Sin enviar", r.Estado);
        Assert.Contains("todavía no se ha enviado", r.Mensaje);
    }

    [Fact]
    public async Task Factura_EnviadaSinRespuestaAun_IndicaQueUseValidar()
    {
        SetupFactura(estadoEnvio: 1, estadoHacienda: 2, ruta: null);

        var r = await _service.ObtenerFacturaAsync(1);

        Assert.False(r.Disponible);
        Assert.Equal("Pendiente", r.Estado);
        Assert.Contains("Validar", r.Mensaje);
    }

    [Theory]
    [InlineData(1, "Aceptado")]
    [InlineData(3, "Rechazado")]
    public async Task Factura_RespondidaPeroSinArchivo_DiceElEstadoYQueFaltaElDetalle(int estadoHacienda, string estadoEsperado)
    {
        SetupFactura(estadoEnvio: 1, estadoHacienda: estadoHacienda);
        _archivos.Setup(a => a.Existe(Ruta)).Returns(false);

        var r = await _service.ObtenerFacturaAsync(1);

        Assert.False(r.Disponible);
        Assert.Equal(estadoEsperado, r.Estado);
        Assert.Contains("no está disponible", r.Mensaje);
    }

    [Fact]
    public async Task Factura_Rechazada_DevuelveElDetalleExactoDeHacienda()
    {
        SetupFactura(estadoEnvio: 1, estadoHacienda: 3);
        SetupArchivo(XmlHacienda("3", "Rechazado", "El comprobante electrónico tiene los siguientes errores: cvc-complex-type.2.4.a: falta ProveedorSistemas"));

        var r = await _service.ObtenerFacturaAsync(1);

        Assert.True(r.Disponible);
        Assert.Equal("Rechazado", r.Estado);
        Assert.Contains("falta ProveedorSistemas", r.Mensaje);
        Assert.Equal("50621042500011028044300100001010000001770100000001", r.Clave);
    }

    [Theory]
    [InlineData("1", "Aceptado")]
    [InlineData("2", "Aceptado parcialmente")]
    [InlineData("3", "Rechazado")]
    public async Task Factura_ElEstadoSalDelCodigoDeMensajeDelXml(string codigo, string estadoEsperado)
    {
        SetupFactura(estadoEnvio: 1, estadoHacienda: 2);
        SetupArchivo(XmlHacienda(codigo, "loquesea", "detalle"));

        var r = await _service.ObtenerFacturaAsync(1);

        Assert.Equal(estadoEsperado, r.Estado);
    }

    [Fact]
    public async Task Factura_RechazadaSinDetalle_DiceQueHaciendaNoIncluyoUno()
    {
        SetupFactura(estadoEnvio: 1, estadoHacienda: 3);
        SetupArchivo(XmlHacienda("3", "Rechazado", detalle: null));

        var r = await _service.ObtenerFacturaAsync(1);

        Assert.True(r.Disponible);
        Assert.Contains("no incluyó un detalle", r.Mensaje);
    }

    [Theory]
    [InlineData(null)]
    [InlineData(".")] // lo que Hacienda manda de verdad en los documentos aceptados
    [InlineData(" - ")]
    public async Task Factura_AceptadaSinDetalleUtil_DiceQueFueSinObservaciones(string? detalle)
    {
        SetupFactura(estadoEnvio: 1, estadoHacienda: 1);
        SetupArchivo(XmlHacienda("1", "Aceptado", detalle));

        var r = await _service.ObtenerFacturaAsync(1);

        Assert.True(r.Disponible);
        Assert.Equal("Hacienda aceptó el documento sin observaciones.", r.Mensaje);
    }

    [Fact]
    public async Task Factura_ArchivoConXmlInvalido_NoLanzaYLoDice()
    {
        SetupFactura(estadoEnvio: 1, estadoHacienda: 3);
        SetupArchivo(Encoding.UTF8.GetBytes("esto no es xml <<<"));

        var r = await _service.ObtenerFacturaAsync(1);

        Assert.False(r.Disponible);
        Assert.Equal("Rechazado", r.Estado);
        Assert.Contains("no se pudo leer", r.Mensaje);
    }

    [Fact]
    public async Task Factura_QueNoExiste_Lanza()
    {
        _facturaRepo.Setup(r => r.ObtenerHistoricoFacturaPorIdAsync(It.IsAny<int>())).ReturnsAsync((HistoricoFacturaDto?)null);

        await Assert.ThrowsAsync<InvalidOperationException>(() => _service.ObtenerFacturaAsync(99));
    }

    [Fact]
    public async Task Nota_Rechazada_LeeSuRespuesta()
    {
        _notaRepo.Setup(r => r.ObtenerHistoricoNotaPorIdAsync(1))
            .ReturnsAsync(new HistoricoNotaDto { EstadoEnvio = 1, EstadoHacienda = 3, DocumentoRespuesta = Ruta });
        SetupArchivo(XmlHacienda("3", "Rechazado", "Detalle de la nota"));

        var r = await _service.ObtenerNotaAsync(1);

        Assert.Equal("Rechazado", r.Estado);
        Assert.Equal("Detalle de la nota", r.Mensaje);
    }

    [Fact]
    public async Task Recepcion_Rechazada_LeeSuRespuesta()
    {
        _recepcionRepo.Setup(r => r.ObtenerHistoricoRecepcionPorIdAsync(1))
            .ReturnsAsync(new HistoricoRecepcionDto { EstadoEnvio = 1, EstadoHacienda = 3, DocumentoRespuesta = Ruta });
        SetupArchivo(XmlHacienda("3", "Rechazado", "Detalle de la recepción"));

        var r = await _service.ObtenerRecepcionAsync(1);

        Assert.Equal("Rechazado", r.Estado);
        Assert.Equal("Detalle de la recepción", r.Mensaje);
    }
}
