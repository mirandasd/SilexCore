using SilexCore.Domain.Dtos;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;

namespace SilexCore.Infrastructure.Services;

public class RecepcionNotificacionService(
    IRecepcionRepository recepcionRepo,
    IUsuarioRepository usuarioRepo,
    IArchivoDocumentoService archivoService,
    IMensajeriaService mensajeria) : IRecepcionNotificacionService
{
    public async Task<NotificarFacturaResult> NotificarRecepcionAsync(int idRecepcionDocumento, bool forzar, string? correoOverride = null)
    {
        var historico = await recepcionRepo.ObtenerHistoricoRecepcionPorIdAsync(idRecepcionDocumento)
            ?? throw new InvalidOperationException($"No se encontró histórico para la recepción {idRecepcionDocumento}.");

        if (historico.EstadoHacienda != 1)
            throw new InvalidOperationException("La recepción todavía no ha sido confirmada por Hacienda; no se puede notificar.");

        if (!forzar && historico.FechaNotificacionCliente is not null)
            return new NotificarFacturaResult { Enviada = false, YaNotificada = true, Destinatario = historico.CorreoNotificacion };

        // El destinatario es el correo real del proveedor (emisor del documento),
        // guardado en sw_cliente -- mismo patrón que Factura/Nota con su cliente.
        // Antes dependía de un valor de configuración fijo (NotificacionesSettings:CorreoCuentasPorPagar)
        // que en producción real quedó con un correo de pruebas sin revertir,
        // mandando todas las notificaciones de Recepción al lugar equivocado.
        var destinatario = correoOverride;
        if (string.IsNullOrWhiteSpace(destinatario))
            destinatario = historico.CorreoEmisor;

        if (string.IsNullOrWhiteSpace(destinatario))
            throw new InvalidOperationException("El proveedor no tiene un correo registrado para notificar.");

        var entidad = await usuarioRepo.ObtenerEntidadReporteAsync(historico.IdEntidad);

        var pdf = await LeerArchivoObligatorioAsync(historico.DocumentoPdf, "PDF de la recepción");
        var xml = await LeerArchivoObligatorioAsync(historico.DocumentoXml, "XML de la recepción");
        var respuesta = await LeerArchivoObligatorioAsync(historico.DocumentoRespuesta, "XML de respuesta de Hacienda");

        var nombreBase = $"{historico.ClaveDocumento}-{historico.Consecutivo}";
        var adjuntos = new List<AdjuntoNotificacion>
        {
            new($"Recepcion_{nombreBase}.pdf", pdf, "application/pdf"),
            new($"Documento_{nombreBase}.xml", xml, "application/xml"),
            new($"Respuesta_{nombreBase}.xml", respuesta, "application/xml")
        };

        var nombreNegocio = string.IsNullOrWhiteSpace(entidad?.RazonSocial) ? entidad?.NombreComercial ?? "su negocio" : entidad.RazonSocial;
        var nombreEmisor = historico.NombreEmisor ?? "un proveedor";

        var asunto = $"Recepción confirmada de {nombreEmisor} -- {nombreNegocio}";
        var cuerpo = await ConstruirCuerpoHtmlAsync(nombreNegocio, nombreEmisor, historico.Consecutivo ?? string.Empty);

        await mensajeria.EnviarNotificacionConAdjuntosAsync(destinatario, asunto, cuerpo, adjuntos);

        var (rows, mensaje) = await recepcionRepo.MarcarNotificacionRecepcionAsync(idRecepcionDocumento, destinatario);
        if (rows <= 0)
            throw new InvalidOperationException($"El correo se envió pero no se pudo marcar la notificación: {mensaje}");

        return new NotificarFacturaResult { Enviada = true, YaNotificada = false, Destinatario = destinatario };
    }

    private async Task<byte[]> LeerArchivoObligatorioAsync(string? rutaAlmacenada, string nombreDescriptivo)
    {
        if (string.IsNullOrWhiteSpace(rutaAlmacenada) || !archivoService.Existe(rutaAlmacenada))
            throw new InvalidOperationException($"Falta el archivo \"{nombreDescriptivo}\" para poder notificar -- todavía no se ha generado/archivado.");

        return await archivoService.LeerAsync(rutaAlmacenada);
    }

    private static async Task<string> ConstruirCuerpoHtmlAsync(string nombreNegocio, string nombreEmisor, string consecutivo)
    {
        var plantilla = await File.ReadAllTextAsync("Plantillas/NotificacionRecepcion.html");
        return plantilla
            .Replace("{NombreNegocio}", nombreNegocio)
            .Replace("{NombreEmisor}", nombreEmisor)
            .Replace("{Consecutivo}", consecutivo);
    }
}
