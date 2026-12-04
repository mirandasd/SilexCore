using SilexCore.Api.Filters;
using System.Text.Json;
using SilexCore.Api.Interfaces;
using SilexCore.Domain.Dtos;
using SilexCore.Domain.Exceptions;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;
using SilexCore.Infrastructure.Helpers;

namespace SilexCore.Api.Endpoints.v1;

public class NotaEndpoints : IEndpointModule
{
    public void RegistrarEndpoints(IEndpointRouteBuilder app)
    {
        var grupo = app.MapGroup("/api/nota")
                       .WithTags("Notas")
                       .RequireAuthorization();

        // --- CONSULTAS (GET) ---

        // Obtener notas (crédito/débito) por negocio -- sin anio/mes, los últimos 100
        // (vista normal). Con ambos, consulta histórica completa de ese mes.
        grupo.MapGet("/negocio/{idEntidad:int}", async (int idEntidad, int? anio, int? mes, INotaRepository notaRepo) =>
        {
            var notas = anio.HasValue && mes.HasValue
                ? await notaRepo.ObtenerNotasPorNegocioYMesAsync(idEntidad, anio.Value, mes.Value)
                : await notaRepo.ObtenerNotasPorNegocioAsync(idEntidad);
            return Results.Ok(notas);
        })
        .WithName("ObtenerNotasPorNegocio");

        // --- CREACIÓN (POST) ---

        // Registrar nota de crédito sobre una factura existente: toma el
        // consecutivo vigente, crea la nota y lo avanza -- todo en una transacción.
        grupo.MapPost("/", async (RegistrarNotaCreditoRequest nota, INotaRepository notaRepo, INotaEnvioService notaEnvio, IBitacoraService bitacora) =>
        {
            var payload = JsonSerializer.Serialize(nota);
            try
            {
                var resultado = await notaRepo.RegistrarNotaCreditoAsync(nota);
                await bitacora.RegistrarNegocioBitacoraAsync(
                    $"Nota de crédito registrada: consecutivo {resultado.Consecutivo}, factura {nota.IdFactura}", payload);

                // Envío automático a Hacienda al registrar (igual que el sistema
                // viejo) -- si falla, la nota queda registrada igual (Pendiente,
                // reintentable con "Enviar" desde la interfaz); no se le avisa al
                // usuario en este momento, solo queda en la bitácora de errores.
                try
                {
                    await notaEnvio.EnviarNotaAsync(resultado.IdNota);
                }
                catch (Exception ex)
                {
                    await bitacora.RegistrarErrorBitacoraAsync(
                        $"No se pudo enviar automáticamente la nota {resultado.IdNota} a Hacienda al registrarla: {ex.Message}", payload);
                }

                return Results.Created("/api/nota", resultado);
            }
            catch (Exception ex) when (ex is InvalidOperationException or ErrorExternoException)
            {
                await bitacora.RegistrarErrorBitacoraAsync($"Error al registrar nota para la factura {nota.IdFactura}: {ex.Message}", payload);
                return Results.BadRequest(new { mensaje = ex.MensajeParaUsuario() });
            }
        })
        .Validar<RegistrarNotaCreditoRequest>()
        .WithName("AgregarNota");

        // Representación gráfica (PDF/HTML) de la nota, vía ReportingService
        grupo.MapGet("/{idNota:int}/reporte", async (int idNota, string? formato, INotaReporteService reporteService) =>
        {
            var resultado = await reporteService.GenerarReporteAsync(idNota, formato ?? "pdf");
            if (resultado is null) return Results.NotFound();

            var (contenido, contentType) = resultado.Value;
            return Results.File(contenido, contentType, contentType == "application/pdf" ? $"nota-{idNota}.pdf" : null);
        });

        // Envía una nota ya registrada a Hacienda (firma + envío vía InvoicingService)
        // y guarda Clave/Estado/rutas en facturacionnotahst.
        grupo.MapPost("/{idNota:int}/enviar", async (int idNota, INotaEnvioService notaEnvio, IBitacoraService bitacora) =>
        {
            try
            {
                var resultado = await notaEnvio.EnviarNotaAsync(idNota);
                await bitacora.RegistrarNegocioBitacoraAsync(
                    $"Nota enviada a Hacienda: clave {resultado.Clave}, estado {resultado.Estado}", string.Empty);
                return Results.Ok(resultado);
            }
            catch (Exception ex) when (ex is InvalidOperationException or ErrorExternoException)
            {
                await bitacora.RegistrarErrorBitacoraAsync($"Error al enviar la nota {idNota} a Hacienda: {ex.Message}", string.Empty);
                return Results.BadRequest(new { mensaje = ex.MensajeParaUsuario() });
            }
        })
        .WithName("EnviarNota");

        // Solo CONSULTA el estado actual en Hacienda (GET, vía InvoicingService),
        // sin reenviar nada -- mismo criterio que /api/factura/{id}/validar.
        grupo.MapGet("/{idNota:int}/validar", async (int idNota, INotaEnvioService notaEnvio, IBitacoraService bitacora) =>
        {
            try
            {
                var resultado = await notaEnvio.ValidarEstadoNotaAsync(idNota);
                await bitacora.RegistrarNegocioBitacoraAsync(
                    $"Estado consultado en Hacienda para la nota {idNota}: {resultado.Estado}", string.Empty);
                return Results.Ok(resultado);
            }
            catch (Exception ex) when (ex is InvalidOperationException or ErrorExternoException)
            {
                await bitacora.RegistrarErrorBitacoraAsync($"Error al consultar el estado de la nota {idNota} en Hacienda: {ex.Message}", string.Empty);
                return Results.BadRequest(new { mensaje = ex.MensajeParaUsuario() });
            }
        })
        .WithName("ValidarEstadoNota");

        // Respuesta de Hacienda ya guardada -- mismo criterio que /api/factura/{id}/respuesta-hacienda.
        grupo.MapGet("/{idNota:int}/respuesta-hacienda", async (int idNota, IRespuestaHaciendaService respuestas, IBitacoraService bitacora) =>
        {
            try
            {
                return Results.Ok(await respuestas.ObtenerNotaAsync(idNota));
            }
            catch (Exception ex) when (ex is InvalidOperationException or ErrorExternoException)
            {
                await bitacora.RegistrarErrorBitacoraAsync($"Error al leer la respuesta de Hacienda de la nota {idNota}: {ex.Message}", string.Empty);
                return Results.BadRequest(new { mensaje = ex.MensajeParaUsuario() });
            }
        })
        .WithName("RespuestaHaciendaNota");

        // Reenvía únicamente el correo al cliente (PDF/XML/Respuesta adjuntos),
        // sin tocar Hacienda -- mismo criterio que /api/factura/{id}/notificar.
        grupo.MapPost("/{idNota:int}/notificar", async (int idNota, NotificarFacturaRequest? body, INotaNotificacionService notaNotificacion, IBitacoraService bitacora) =>
        {
            try
            {
                var resultado = await notaNotificacion.NotificarNotaAsync(idNota, forzar: true, body?.Correo);
                await bitacora.RegistrarNegocioBitacoraAsync(
                    $"Notificación reenviada para la nota {idNota} a {resultado.Destinatario}", string.Empty);
                return Results.Ok(resultado);
            }
            catch (Exception ex) when (ex is InvalidOperationException or ErrorExternoException)
            {
                await bitacora.RegistrarErrorBitacoraAsync($"Error al notificar la nota {idNota}: {ex.Message}", string.Empty);
                return Results.BadRequest(new { mensaje = ex.MensajeParaUsuario() });
            }
        })
        .ValidarSiHayCuerpo<NotificarFacturaRequest>()
        .WithName("NotificarNota");

        // Paquete descargable (.zip) con PDF + XML + Respuesta de Hacienda ya
        // archivados -- mismo criterio que /api/factura/{id}/paquete.
        grupo.MapGet("/{idNota:int}/paquete", async (int idNota, INotaRepository notaRepo, IArchivoDocumentoService archivos) =>
        {
            var historico = await notaRepo.ObtenerHistoricoNotaPorIdAsync(idNota);
            if (historico is null) return Results.NotFound();

            if (string.IsNullOrWhiteSpace(historico.DocumentoPdf) || !archivos.Existe(historico.DocumentoPdf) ||
                string.IsNullOrWhiteSpace(historico.DocumentoXml) || !archivos.Existe(historico.DocumentoXml) ||
                string.IsNullOrWhiteSpace(historico.DocumentoRespuesta) || !archivos.Existe(historico.DocumentoRespuesta))
            {
                return Results.Problem("Los archivos de esta nota todavía no están disponibles (PDF/XML/Respuesta).", statusCode: 409);
            }

            var pdf = await archivos.LeerAsync(historico.DocumentoPdf);
            var xml = await archivos.LeerAsync(historico.DocumentoXml);
            var respuesta = await archivos.LeerAsync(historico.DocumentoRespuesta);

            var nombreBase = $"Nota_{historico.Clave ?? historico.Consecutivo ?? idNota.ToString()}";
            var zip = PaqueteDocumentoHelper.Comprimir(nombreBase, pdf, xml, respuesta);
            return Results.File(zip, "application/zip", $"{nombreBase}.zip");
        });
    }
}
