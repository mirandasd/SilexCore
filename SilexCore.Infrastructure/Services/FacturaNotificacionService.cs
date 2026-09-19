using SilexCore.Domain.Dtos;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;

namespace SilexCore.Infrastructure.Services;

public class FacturaNotificacionService(
    IFacturaRepository facturaRepo,
    IClienteRepository clienteRepo,
    IUsuarioRepository usuarioRepo,
    IArchivoDocumentoService archivoService,
    IMensajeriaService mensajeria) : IFacturaNotificacionService
{
    public async Task<NotificarFacturaResult> NotificarFacturaAsync(int idFactura, bool forzar, string? correoOverride = null)
    {
        var historico = await facturaRepo.ObtenerHistoricoFacturaPorIdAsync(idFactura)
            ?? throw new InvalidOperationException($"No se encontró histórico para la factura {idFactura}.");

        if (historico.EstadoHacienda != 1)
            throw new InvalidOperationException("La factura todavía no ha sido aceptada por Hacienda; no se puede notificar.");

        if (!forzar && historico.FechaNotificacionCliente is not null)
            return new NotificarFacturaResult { Enviada = false, YaNotificada = true, Destinatario = historico.CorreoNotificacion };

        // Se busca siempre (no solo cuando falta destinatario) -- el nombre del
        // cliente y del negocio se usan para personalizar el asunto/cuerpo del
        // correo, sin importar si el correo final es el del cliente o uno de reemplazo.
        var cliente = await clienteRepo.ObtenerClientePorIdAsync(historico.IdCliente);
        var entidad = await usuarioRepo.ObtenerEntidadReporteAsync(historico.IdEntidad);

        var destinatario = correoOverride;
        if (string.IsNullOrWhiteSpace(destinatario))
            destinatario = cliente?.Correo;

        if (string.IsNullOrWhiteSpace(destinatario))
            throw new InvalidOperationException("El cliente no tiene un correo registrado para notificar.");

        var pdf = await LeerArchivoObligatorioAsync(historico.DocumentoPdf, "PDF de la factura");
        var xml = await LeerArchivoObligatorioAsync(historico.DocumentoXml, "XML de la factura");
        var respuesta = await LeerArchivoObligatorioAsync(historico.DocumentoRespuesta, "XML de respuesta de Hacienda");

        var adjuntos = new List<AdjuntoNotificacion>
        {
            new($"Factura_{historico.Clave}.pdf", pdf, "application/pdf"),
            new($"Documento_{historico.Clave}.xml", xml, "application/xml"),
            new($"Respuesta_{historico.Clave}.xml", respuesta, "application/xml")
        };

        // El cliente recibe la factura a nombre de la razón social (nombre legal
        // ante Hacienda) -- el nombre comercial puede diferir (ej. "KERLING S.A"
        // vs. razón social "QUEBRADORES RIO CLARO") y no es el que el negocio
        // quiere mostrar en este correo.
        var nombreNegocio = string.IsNullOrWhiteSpace(entidad?.RazonSocial) ? entidad?.NombreComercial ?? "su proveedor" : entidad.RazonSocial;
        var nombreCliente = cliente?.Nombre ?? "cliente";

        var asunto = $"Usted ha recibido una factura electrónica de {nombreNegocio}";
        var cuerpo = await ConstruirCuerpoHtmlAsync(nombreCliente, nombreNegocio, historico.Clave ?? string.Empty);

        await mensajeria.EnviarNotificacionConAdjuntosAsync(destinatario, asunto, cuerpo, adjuntos);

        var (rows, mensaje) = await facturaRepo.MarcarNotificacionFacturaAsync(idFactura, destinatario);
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

    // Misma convención que AuthService.Api/Application/UsuarioService.cs para el
    // correo de credenciales: una plantilla .html real (con su propio <style>,
    // no estilos inline sueltos) copiada al output de SilexCore.Api
    // (Plantillas/NotificacionFactura.html, ver SilexCore.Api.csproj) y
    // reemplazo de placeholders {Placeholder} en texto plano.
    private static async Task<string> ConstruirCuerpoHtmlAsync(string nombreCliente, string nombreNegocio, string clave)
    {
        var plantilla = await File.ReadAllTextAsync("Plantillas/NotificacionFactura.html");
        return plantilla
            .Replace("{NombreNegocio}", nombreNegocio)
            .Replace("{NombreCliente}", nombreCliente)
            .Replace("{Clave}", clave);
    }
}
