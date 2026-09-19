using SilexCore.Domain.Dtos;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;

namespace SilexCore.Infrastructure.Services;

public class NotaNotificacionService(
    INotaRepository notaRepo,
    IClienteRepository clienteRepo,
    IUsuarioRepository usuarioRepo,
    IArchivoDocumentoService archivoService,
    IMensajeriaService mensajeria) : INotaNotificacionService
{
    public async Task<NotificarFacturaResult> NotificarNotaAsync(int idNota, bool forzar, string? correoOverride = null)
    {
        var historico = await notaRepo.ObtenerHistoricoNotaPorIdAsync(idNota)
            ?? throw new InvalidOperationException($"No se encontró histórico para la nota {idNota}.");

        if (historico.EstadoHacienda != 1)
            throw new InvalidOperationException("La nota todavía no ha sido aceptada por Hacienda; no se puede notificar.");

        if (!forzar && historico.FechaNotificacionCliente is not null)
            return new NotificarFacturaResult { Enviada = false, YaNotificada = true, Destinatario = historico.CorreoNotificacion };

        var cliente = await clienteRepo.ObtenerClientePorIdAsync(historico.IdCliente);
        var entidad = await usuarioRepo.ObtenerEntidadReporteAsync(historico.IdEntidad);

        var destinatario = correoOverride;
        if (string.IsNullOrWhiteSpace(destinatario))
            destinatario = cliente?.Correo;

        if (string.IsNullOrWhiteSpace(destinatario))
            throw new InvalidOperationException("El cliente no tiene un correo registrado para notificar.");

        var pdf = await LeerArchivoObligatorioAsync(historico.DocumentoPdf, "PDF de la nota");
        var xml = await LeerArchivoObligatorioAsync(historico.DocumentoXml, "XML de la nota");
        var respuesta = await LeerArchivoObligatorioAsync(historico.DocumentoRespuesta, "XML de respuesta de Hacienda");

        var adjuntos = new List<AdjuntoNotificacion>
        {
            new($"Nota_{historico.Clave}.pdf", pdf, "application/pdf"),
            new($"Documento_{historico.Clave}.xml", xml, "application/xml"),
            new($"Respuesta_{historico.Clave}.xml", respuesta, "application/xml")
        };

        // Mismo criterio que FacturaNotificacionService: se muestra la razón
        // social del negocio, no el nombre comercial.
        var nombreNegocio = string.IsNullOrWhiteSpace(entidad?.RazonSocial) ? entidad?.NombreComercial ?? "su proveedor" : entidad.RazonSocial;
        var nombreCliente = cliente?.Nombre ?? "cliente";

        var asunto = $"Usted ha recibido una nota de crédito electrónica de {nombreNegocio}";
        var cuerpo = await ConstruirCuerpoHtmlAsync(nombreCliente, nombreNegocio, historico.Clave ?? string.Empty);

        await mensajeria.EnviarNotificacionConAdjuntosAsync(destinatario, asunto, cuerpo, adjuntos);

        var (rows, mensaje) = await notaRepo.MarcarNotificacionNotaAsync(idNota, destinatario);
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

    private static async Task<string> ConstruirCuerpoHtmlAsync(string nombreCliente, string nombreNegocio, string clave)
    {
        var plantilla = await File.ReadAllTextAsync("Plantillas/NotificacionNota.html");
        return plantilla
            .Replace("{NombreNegocio}", nombreNegocio)
            .Replace("{NombreCliente}", nombreCliente)
            .Replace("{Clave}", clave);
    }
}
