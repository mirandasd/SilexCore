using SilexCore.Api.Filters;
using System.Text.Json;
using SilexCore.Api.Interfaces;
using SilexCore.Domain.Dtos;
using SilexCore.Domain.Exceptions;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;
using SilexCore.Infrastructure.Helpers;

namespace SilexCore.Api.Endpoints.v1;

public class RecepcionEndpoints : IEndpointModule
{
    public void RegistrarEndpoints(IEndpointRouteBuilder app)
    {
        var grupo = app.MapGroup("/api/recepcion")
                       .WithTags("Recepcion")
                       .RequireAuthorization();

        // --- CONSULTAS (GET) ---

        // Obtener documentos de recepción por negocio -- sin anio/mes, los últimos 100
        // (vista normal). Con ambos, consulta histórica completa de ese mes.
        grupo.MapGet("/negocio/{idEntidad:int}", async (int idEntidad, int? anio, int? mes, IRecepcionRepository recepcionRepo) =>
        {
            var recepciones = anio.HasValue && mes.HasValue
                ? await recepcionRepo.ObtenerRecepcionesPorNegocioYMesAsync(idEntidad, anio.Value, mes.Value)
                : await recepcionRepo.ObtenerRecepcionesPorNegocioAsync(idEntidad);
            return Results.Ok(recepciones);
        })
        .WithName("ObtenerRecepcionesPorNegocio");

        // Validar si una clave de Hacienda ya fue recibida (para evitar duplicados)
        grupo.MapGet("/validar-clave/{clave}", async (string clave, IRecepcionRepository recepcionRepo) =>
        {
            var idExistente = await recepcionRepo.ValidarClaveRecepcionDeDocumentoAsync(clave);
            return Results.Ok(new { Existe = idExistente is not null, IdRecepcion = idExistente });
        })
        .WithName("ValidarClaveRecepcionDeDocumento");

        // Representación gráfica (PDF/HTML) de la recepción, vía ReportingService
        grupo.MapGet("/{idRecepcionDocumento:int}/reporte", async (int idRecepcionDocumento, string? formato, IRecepcionReporteService reporteService) =>
        {
            var resultado = await reporteService.GenerarReporteAsync(idRecepcionDocumento, formato ?? "pdf");
            if (resultado is null) return Results.NotFound();

            var (contenido, contentType) = resultado.Value;
            return Results.File(contenido, contentType, contentType == "application/pdf" ? $"recepcion-{idRecepcionDocumento}.pdf" : null);
        })
        .WithName("GenerarReporteRecepcion");

        // --- CREACIÓN (POST) ---

        // Registrar un documento de recepción (factura de un tercero). La
        // notificación a cuentas por pagar ya NO se envía acá -- va DESPUÉS de
        // que Hacienda confirma la recepción (ver /enviar), con el PDF/XML/
        // Respuesta reales adjuntos, en vez de un aviso de texto plano prematuro.
        grupo.MapPost("/", async (RecepcionRequest recepcion, IRecepcionRepository recepcionRepo, IRecepcionEnvioService recepcionEnvio, IBitacoraService bitacora) =>
        {
            var (rows, mensaje) = await recepcionRepo.AgregarRecepcionAsync(recepcion);
            var payload = JsonSerializer.Serialize(recepcion);

            if (rows <= 0)
            {
                await bitacora.RegistrarErrorBitacoraAsync($"Error al registrar recepción de {recepcion.NombreEmisor}: {mensaje}", payload);
                return Results.BadRequest(mensaje);
            }

            await bitacora.RegistrarNegocioBitacoraAsync($"Recepción registrada de {recepcion.NombreEmisor} por {recepcion.Total:C}", payload);

            // Envío automático a Hacienda al registrar (igual que el sistema viejo) --
            // si falla, la recepción queda registrada igual (Pendiente, reintentable
            // con "Enviar" desde la interfaz); no se le avisa al usuario en este
            // momento, solo queda en la bitácora de errores. AgregarRecepcionDocumento
            // devuelve el id nuevo como texto en `mensaje` (mismo patrón que AgregarFactura).
            if (int.TryParse(mensaje, out var idRecepcionNueva))
            {
                try
                {
                    await recepcionEnvio.EnviarRecepcionAsync(idRecepcionNueva);
                }
                catch (Exception ex)
                {
                    await bitacora.RegistrarErrorBitacoraAsync(
                        $"No se pudo enviar automáticamente la recepción {idRecepcionNueva} a Hacienda al registrarla: {ex.Message}", payload);
                }
            }

            return Results.Created("/api/recepcion", new { mensaje });
        })
        .Validar<RecepcionRequest>()
        .WithName("AgregarRecepcion");

        // Envía el mensaje receptor (aceptación/rechazo) a Hacienda (firma + envío vía
        // InvoicingService) y guarda Consecutivo/Estado/rutas en facturacionrecepcionhst.
        grupo.MapPost("/{idRecepcionDocumento:int}/enviar", async (int idRecepcionDocumento, IRecepcionEnvioService recepcionEnvio, IBitacoraService bitacora) =>
        {
            try
            {
                var resultado = await recepcionEnvio.EnviarRecepcionAsync(idRecepcionDocumento);
                await bitacora.RegistrarNegocioBitacoraAsync(
                    $"Recepción enviada a Hacienda: consecutivo {resultado.Consecutivo}, estado {resultado.Estado}", string.Empty);
                return Results.Ok(resultado);
            }
            catch (Exception ex) when (ex is InvalidOperationException or ErrorExternoException)
            {
                await bitacora.RegistrarErrorBitacoraAsync($"Error al enviar la recepción {idRecepcionDocumento} a Hacienda: {ex.Message}", string.Empty);
                return Results.BadRequest(new { mensaje = ex.MensajeParaUsuario() });
            }
        })
        .WithName("EnviarRecepcion");

        // Solo CONSULTA el estado actual en Hacienda (GET, vía InvoicingService),
        // sin reenviar nada -- mismo criterio que /api/factura/{id}/validar.
        grupo.MapGet("/{idRecepcionDocumento:int}/validar", async (int idRecepcionDocumento, IRecepcionEnvioService recepcionEnvio, IBitacoraService bitacora) =>
        {
            try
            {
                var resultado = await recepcionEnvio.ValidarEstadoRecepcionAsync(idRecepcionDocumento);
                await bitacora.RegistrarNegocioBitacoraAsync(
                    $"Estado consultado en Hacienda para la recepción {idRecepcionDocumento}: {resultado.Estado}", string.Empty);
                return Results.Ok(resultado);
            }
            catch (Exception ex) when (ex is InvalidOperationException or ErrorExternoException)
            {
                await bitacora.RegistrarErrorBitacoraAsync($"Error al consultar el estado de la recepción {idRecepcionDocumento} en Hacienda: {ex.Message}", string.Empty);
                return Results.BadRequest(new { mensaje = ex.MensajeParaUsuario() });
            }
        })
        .WithName("ValidarEstadoRecepcion");

        // Respuesta de Hacienda ya guardada -- mismo criterio que /api/factura/{id}/respuesta-hacienda.
        grupo.MapGet("/{idRecepcionDocumento:int}/respuesta-hacienda", async (int idRecepcionDocumento, IRespuestaHaciendaService respuestas, IBitacoraService bitacora) =>
        {
            try
            {
                return Results.Ok(await respuestas.ObtenerRecepcionAsync(idRecepcionDocumento));
            }
            catch (Exception ex) when (ex is InvalidOperationException or ErrorExternoException)
            {
                await bitacora.RegistrarErrorBitacoraAsync($"Error al leer la respuesta de Hacienda de la recepción {idRecepcionDocumento}: {ex.Message}", string.Empty);
                return Results.BadRequest(new { mensaje = ex.MensajeParaUsuario() });
            }
        })
        .WithName("RespuestaHaciendaRecepcion");

        // Reenvía únicamente el correo a cuentas por pagar (PDF/XML/Respuesta
        // adjuntos), sin tocar Hacienda -- mismo criterio que /api/factura/{id}/notificar.
        grupo.MapPost("/{idRecepcionDocumento:int}/notificar", async (int idRecepcionDocumento, NotificarFacturaRequest? body, IRecepcionNotificacionService recepcionNotificacion, IBitacoraService bitacora) =>
        {
            try
            {
                var resultado = await recepcionNotificacion.NotificarRecepcionAsync(idRecepcionDocumento, forzar: true, body?.Correo);
                await bitacora.RegistrarNegocioBitacoraAsync(
                    $"Notificación reenviada para la recepción {idRecepcionDocumento} a {resultado.Destinatario}", string.Empty);
                return Results.Ok(resultado);
            }
            catch (Exception ex) when (ex is InvalidOperationException or ErrorExternoException)
            {
                await bitacora.RegistrarErrorBitacoraAsync($"Error al notificar la recepción {idRecepcionDocumento}: {ex.Message}", string.Empty);
                return Results.BadRequest(new { mensaje = ex.MensajeParaUsuario() });
            }
        })
        .ValidarSiHayCuerpo<NotificarFacturaRequest>()
        .WithName("NotificarRecepcion");

        // Paquete descargable (.zip) con PDF + XML + Respuesta de Hacienda ya
        // archivados -- mismo criterio que /api/factura/{id}/paquete.
        grupo.MapGet("/{idRecepcionDocumento:int}/paquete", async (int idRecepcionDocumento, IRecepcionRepository recepcionRepo, IArchivoDocumentoService archivos) =>
        {
            var historico = await recepcionRepo.ObtenerHistoricoRecepcionPorIdAsync(idRecepcionDocumento);
            if (historico is null) return Results.NotFound();

            if (string.IsNullOrWhiteSpace(historico.DocumentoPdf) || !archivos.Existe(historico.DocumentoPdf) ||
                string.IsNullOrWhiteSpace(historico.DocumentoXml) || !archivos.Existe(historico.DocumentoXml) ||
                string.IsNullOrWhiteSpace(historico.DocumentoRespuesta) || !archivos.Existe(historico.DocumentoRespuesta))
            {
                return Results.Problem("Los archivos de esta recepción todavía no están disponibles (PDF/XML/Respuesta).", statusCode: 409);
            }

            var pdf = await archivos.LeerAsync(historico.DocumentoPdf);
            var xml = await archivos.LeerAsync(historico.DocumentoXml);
            var respuesta = await archivos.LeerAsync(historico.DocumentoRespuesta);

            var nombreBase = $"Recepcion_{historico.Consecutivo ?? idRecepcionDocumento.ToString()}";
            var zip = PaqueteDocumentoHelper.Comprimir(nombreBase, pdf, xml, respuesta);
            return Results.File(zip, "application/zip", $"{nombreBase}.zip");
        });
    }
}
