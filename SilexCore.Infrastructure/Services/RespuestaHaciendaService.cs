using System.Xml;
using System.Xml.Linq;
using SilexCore.Domain.Dtos;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;

namespace SilexCore.Infrastructure.Services;

public class RespuestaHaciendaService(
    IFacturaRepository facturaRepo,
    INotaRepository notaRepo,
    IRecepcionRepository recepcionRepo,
    IArchivoDocumentoService archivos) : IRespuestaHaciendaService
{
    public async Task<RespuestaHaciendaResult> ObtenerFacturaAsync(int idFactura)
    {
        var h = await facturaRepo.ObtenerHistoricoFacturaPorIdAsync(idFactura)
            ?? throw new InvalidOperationException($"No se encontró la factura {idFactura}.");
        return await ConstruirAsync(h.EstadoEnvio, h.EstadoHacienda, h.Clave, h.Fecha, h.DocumentoRespuesta);
    }

    public async Task<RespuestaHaciendaResult> ObtenerNotaAsync(int idNota)
    {
        var h = await notaRepo.ObtenerHistoricoNotaPorIdAsync(idNota)
            ?? throw new InvalidOperationException($"No se encontró la nota {idNota}.");
        return await ConstruirAsync(h.EstadoEnvio, h.EstadoHacienda, h.Clave, h.Fecha, h.DocumentoRespuesta);
    }

    public async Task<RespuestaHaciendaResult> ObtenerRecepcionAsync(int idRecepcionDocumento)
    {
        var h = await recepcionRepo.ObtenerHistoricoRecepcionPorIdAsync(idRecepcionDocumento)
            ?? throw new InvalidOperationException($"No se encontró la recepción {idRecepcionDocumento}.");
        return await ConstruirAsync(h.EstadoEnvio, h.EstadoHacienda, h.ClaveDocumento, h.Fecha, h.DocumentoRespuesta);
    }

    private async Task<RespuestaHaciendaResult> ConstruirAsync(int estadoEnvio, int estadoHacienda, string? clave, string? fecha, string? rutaRespuesta)
    {
        if (estadoEnvio != 1)
        {
            return new RespuestaHaciendaResult
            {
                Estado = "Sin enviar",
                Clave = clave,
                Fecha = fecha,
                Mensaje = "Este documento todavía no se ha enviado a Hacienda, o el último intento de envío falló. Usa \"Enviar\" para intentarlo."
            };
        }

        // Mismo criterio que el resto del sistema: 1 = Aceptado, 3 = Rechazado, cualquier otro = Pendiente.
        var estadoGuardado = estadoHacienda switch { 1 => "Aceptado", 3 => "Rechazado", _ => "Pendiente" };

        if (string.IsNullOrWhiteSpace(rutaRespuesta) || !archivos.Existe(rutaRespuesta))
        {
            return new RespuestaHaciendaResult
            {
                Estado = estadoGuardado,
                Clave = clave,
                Fecha = fecha,
                Mensaje = estadoHacienda is 1 or 3
                    ? $"Hacienda ya respondió ({estadoGuardado.ToLowerInvariant()}), pero el archivo con el detalle de su respuesta no está disponible."
                    : "Hacienda todavía no ha respondido este documento. Usa \"Validar\" para consultar su estado."
            };
        }

        XDocument xml;
        try
        {
            var bytes = await archivos.LeerAsync(rutaRespuesta);
            using var stream = new MemoryStream(bytes);
            using var reader = XmlReader.Create(stream, new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null });
            xml = XDocument.Load(reader);
        }
        catch (Exception ex) when (ex is XmlException or IOException or UnauthorizedAccessException)
        {
            return new RespuestaHaciendaResult
            {
                Estado = estadoGuardado,
                Clave = clave,
                Fecha = fecha,
                Mensaje = "El archivo de respuesta de Hacienda existe pero no se pudo leer."
            };
        }

        // Los namespaces cambian entre versiones del esquema (v4.3, v4.4...), por eso se
        // busca por nombre local. Mensaje: 1 = aceptado, 2 = aceptado parcialmente, 3 = rechazado.
        var estado = Valor(xml, "Mensaje") switch
        {
            "1" => "Aceptado",
            "2" => "Aceptado parcialmente",
            "3" => "Rechazado",
            _ => Valor(xml, "EstadoMensaje") ?? estadoGuardado
        };

        // Las respuestas de documentos aceptados suelen traer un detalle vacío o de un
        // solo signo (".") -- sin letras ni números no dice nada, mostrarlo confunde.
        var detalle = Valor(xml, "DetalleMensaje");
        if (detalle is not null && !detalle.Any(char.IsLetterOrDigit))
            detalle = null;

        return new RespuestaHaciendaResult
        {
            Disponible = true,
            Estado = estado,
            Clave = Valor(xml, "Clave") ?? clave,
            Fecha = fecha,
            Mensaje = detalle ?? (estado == "Aceptado"
                ? "Hacienda aceptó el documento sin observaciones."
                : "Hacienda no incluyó un detalle en su respuesta.")
        };
    }

    private static string? Valor(XDocument xml, string nombreLocal)
    {
        var valor = xml.Descendants().FirstOrDefault(e => e.Name.LocalName == nombreLocal)?.Value.Trim();
        return string.IsNullOrEmpty(valor) ? null : valor;
    }
}
