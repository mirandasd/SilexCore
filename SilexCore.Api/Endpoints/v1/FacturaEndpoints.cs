using SilexCore.Api.Filters;
using System.Text.Json;
using SilexCore.Api.Interfaces;
using SilexCore.Domain.Dtos;
using SilexCore.Domain.Exceptions;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;
using SilexCore.Infrastructure.Helpers;

namespace SilexCore.Api.Endpoints.v1
{
    public class FacturaEndpoints : IEndpointModule
    {
        public void RegistrarEndpoints(IEndpointRouteBuilder app)
        {
            var grupo = app.MapGroup("/api/factura")
                           .RequireAuthorization();

            // --- CONSULTAS (GET) ---

            // Obtener facturas por negocio -- sin anio/mes, los últimos 100 (vista normal).
            // Con ambos, consulta histórica completa de ese mes (sin límite de 100) para
            // encontrar documentos viejos que ya salieron de esa ventana reciente.
            grupo.MapGet("/negocio/{idEntidad:int}", async (int idEntidad, int? anio, int? mes, IFacturaRepository facturaRepo) =>
            {
                var facturas = anio.HasValue && mes.HasValue
                    ? await facturaRepo.ObtenerFacturasPorNegocioYMesAsync(idEntidad, anio.Value, mes.Value)
                    : await facturaRepo.ObtenerFacturasPorNegocioAsync(idEntidad);
                return Results.Ok(facturas);
            });

            // Obtener factura por consecutivo y negocio
            grupo.MapGet("/negocio/{idEntidad:int}/consecutivo/{consecutivo}", async (int idEntidad, string consecutivo, IFacturaRepository facturaRepo) =>
            {
                var facturas = await facturaRepo.ObtenerFacturaPorConsecutivoYNegocioAsync(idEntidad, consecutivo);
                return Results.Ok(facturas);
            });

            // Buscar factura(s) por sufijo de consecutivo -- para elegir el documento
            // de referencia al armar una nota de crédito.
            grupo.MapGet("/negocio/{idEntidad:int}/buscar-para-nota/{consecutivo}", async (int idEntidad, string consecutivo, IFacturaRepository facturaRepo) =>
            {
                var facturas = await facturaRepo.BuscarFacturaParaNotaAsync(idEntidad, consecutivo);
                return Results.Ok(facturas);
            })
            .WithName("BuscarFacturaParaNota");

            // Obtener factura completa por ID
            grupo.MapGet("/{idFactura:int}", async (int idFactura, IFacturaRepository facturaRepo) =>
            {
                var factura = await facturaRepo.ObtenerFacturaPorIdAsync(idFactura);
                return factura is not null ? Results.Ok(factura) : Results.NotFound();
            });

            // Obtener histórico de factura por ID
            grupo.MapGet("/{idFactura:int}/historico", async (int idFactura, IFacturaRepository facturaRepo) =>
            {
                var historico = await facturaRepo.ObtenerHistoricoFacturaPorIdAsync(idFactura);
                return historico is not null ? Results.Ok(historico) : Results.NotFound();
            });

            grupo.MapGet("/cliente/{idCliente:int}/exoneraciones", async (int idCliente, IFacturaRepository facturaRepo) =>
            {
                var exoneraciones = await facturaRepo.ObtenerExoneracionPorIdClienteAsync(idCliente);
                return exoneraciones != null && exoneraciones.Any()
                    ? Results.Ok(exoneraciones)
                    : Results.NotFound($"No se encontraron exoneraciones activas para el cliente con ID {idCliente}.");
            });

            // CABYS autorizados de una exoneración ya guardada (solo aplica si PoseeCabys)
            grupo.MapGet("/exoneracion/{idExoneracion:int}/cabys", async (int idExoneracion, IFacturaRepository facturaRepo) =>
            {
                var cabys = await facturaRepo.ObtenerExoneracionCabysPorIdAsync(idExoneracion);
                return Results.Ok(cabys);
            });

            // --- CREACIÓN (POST) ---

            // Registra una exoneración para un cliente (o la recarga, si ya existía: la
            // SP hace get-or-create por numeroDocumento+autorizacion+tipoAutorizacion).
            grupo.MapPost("/exoneracion", async (ExoneracionRequest exoneracion, IFacturaRepository facturaRepo) =>
            {
                var (rows, mensaje) = await facturaRepo.AgregarExoneracionAsync(exoneracion);
                return rows > 0 ? Results.Ok(new { idExoneracion = mensaje }) : Results.BadRequest(mensaje);
            })
            .Validar<ExoneracionRequest>();

            // Registra la factura completa: cliente (se crea si hace falta), consecutivo,
            // encabezado, detalle (con o sin exoneración por línea) y actualiza el
            // consecutivo al final. Todo en una sola transacción.
            grupo.MapPost("/", async (RegistrarFacturaRequest factura, IFacturaRepository facturaRepo, IFacturaEnvioService facturaEnvio, IBitacoraService bitacora) =>
            {
                var payload = JsonSerializer.Serialize(factura);
                try
                {
                    var resultado = await facturaRepo.RegistrarFacturaCompletaAsync(factura);
                    await bitacora.RegistrarNegocioBitacoraAsync(
                        $"Factura registrada: consecutivo {resultado.Consecutivo}, cliente {resultado.IdCliente}", payload);

                    // Envío automático a Hacienda al registrar (igual que el sistema
                    // viejo) -- si falla, la factura queda registrada igual (Pendiente,
                    // reintentable con "Enviar" desde la interfaz); no se le avisa al
                    // usuario en este momento, solo queda en la bitácora de errores.
                    try
                    {
                        await facturaEnvio.EnviarFacturaAsync(resultado.IdFactura);
                    }
                    catch (Exception ex)
                    {
                        await bitacora.RegistrarErrorBitacoraAsync(
                            $"No se pudo enviar automáticamente la factura {resultado.IdFactura} a Hacienda al registrarla: {ex.Message}", payload);
                    }

                    return Results.Created($"/api/factura/{resultado.IdFactura}", resultado);
                }
                catch (Exception ex) when (ex is InvalidOperationException or ErrorExternoException)
                {
                    await bitacora.RegistrarErrorBitacoraAsync($"Error al registrar factura: {ex.Message}", payload);
                    return Results.BadRequest(new { mensaje = ex.MensajeParaUsuario() });
                }
            })
            .Validar<RegistrarFacturaRequest>()
            .WithName("RegistrarFactura");

            // Envía una factura ya registrada a Hacienda (firma + envío vía
            // InvoicingService) y guarda Clave/Estado/rutas en facturacionfacturahst.
            grupo.MapPost("/{idFactura:int}/enviar", async (int idFactura, IFacturaEnvioService facturaEnvio, IBitacoraService bitacora) =>
            {
                try
                {
                    var resultado = await facturaEnvio.EnviarFacturaAsync(idFactura);
                    await bitacora.RegistrarNegocioBitacoraAsync(
                        $"Factura {idFactura} enviada a Hacienda: clave {resultado.Clave}, estado {resultado.Estado}", string.Empty);
                    return Results.Ok(resultado);
                }
                catch (Exception ex) when (ex is InvalidOperationException or ErrorExternoException)
                {
                    await bitacora.RegistrarErrorBitacoraAsync($"Error al enviar la factura {idFactura} a Hacienda: {ex.Message}", string.Empty);
                    return Results.BadRequest(new { mensaje = ex.MensajeParaUsuario() });
                }
            })
            .WithName("EnviarFactura");

            // Solo CONSULTA el estado actual en Hacienda (GET, vía InvoicingService),
            // sin reenviar nada ni tocar facturacionfacturahst -- para el botón
            // "Validar" sobre un documento Pendiente que ya se envió y podría seguir
            // "procesando" en la cola de Hacienda.
            grupo.MapGet("/{idFactura:int}/validar", async (int idFactura, IFacturaEnvioService facturaEnvio, IBitacoraService bitacora) =>
            {
                try
                {
                    var resultado = await facturaEnvio.ValidarEstadoFacturaAsync(idFactura);
                    await bitacora.RegistrarNegocioBitacoraAsync(
                        $"Estado consultado en Hacienda para la factura {idFactura}: {resultado.Estado}", string.Empty);
                    return Results.Ok(resultado);
                }
                catch (Exception ex) when (ex is InvalidOperationException or ErrorExternoException)
                {
                    await bitacora.RegistrarErrorBitacoraAsync($"Error al consultar el estado de la factura {idFactura} en Hacienda: {ex.Message}", string.Empty);
                    return Results.BadRequest(new { mensaje = ex.MensajeParaUsuario() });
                }
            })
            .WithName("ValidarEstadoFactura");

            // Respuesta de Hacienda ya guardada (DetalleMensaje del XML) -- para ver rápido
            // por qué una factura fue rechazada. No consulta a Hacienda (eso es /validar).
            grupo.MapGet("/{idFactura:int}/respuesta-hacienda", async (int idFactura, IRespuestaHaciendaService respuestas, IBitacoraService bitacora) =>
            {
                try
                {
                    return Results.Ok(await respuestas.ObtenerFacturaAsync(idFactura));
                }
                catch (Exception ex) when (ex is InvalidOperationException or ErrorExternoException)
                {
                    await bitacora.RegistrarErrorBitacoraAsync($"Error al leer la respuesta de Hacienda de la factura {idFactura}: {ex.Message}", string.Empty);
                    return Results.BadRequest(new { mensaje = ex.MensajeParaUsuario() });
                }
            })
            .WithName("RespuestaHaciendaFactura");

            // Reenvía únicamente el correo al cliente (PDF/XML/Respuesta adjuntos),
            // sin tocar Hacienda -- para cuando el envío ya quedó Aceptado pero el
            // correo falló o el cliente tiene el buzón lleno. `forzar: true` es la
            // única diferencia con la notificación que corre sola dentro de /enviar:
            // reenvía sin importar si ya se había notificado antes.
            grupo.MapPost("/{idFactura:int}/notificar", async (int idFactura, NotificarFacturaRequest? body, IFacturaNotificacionService facturaNotificacion, IBitacoraService bitacora) =>
            {
                try
                {
                    var resultado = await facturaNotificacion.NotificarFacturaAsync(idFactura, forzar: true, body?.Correo);
                    await bitacora.RegistrarNegocioBitacoraAsync(
                        $"Notificación reenviada para la factura {idFactura} a {resultado.Destinatario}", string.Empty);
                    return Results.Ok(resultado);
                }
                catch (Exception ex) when (ex is InvalidOperationException or ErrorExternoException)
                {
                    await bitacora.RegistrarErrorBitacoraAsync($"Error al notificar la factura {idFactura}: {ex.Message}", string.Empty);
                    return Results.BadRequest(new { mensaje = ex.MensajeParaUsuario() });
                }
            })
            .ValidarSiHayCuerpo<NotificarFacturaRequest>()
            .WithName("NotificarFactura");

            // Representación gráfica (PDF/HTML) de la factura, vía ReportingService
            grupo.MapGet("/{idFactura:int}/reporte", async (int idFactura, string? formato, IFacturaReporteService reporteService) =>
            {
                var resultado = await reporteService.GenerarReporteAsync(idFactura, formato ?? "pdf");
                if (resultado is null) return Results.NotFound();

                var (contenido, contentType) = resultado.Value;
                return Results.File(contenido, contentType, contentType == "application/pdf" ? $"factura-{idFactura}.pdf" : null);
            });

            // Paquete descargable (.zip) con PDF + XML + Respuesta de Hacienda ya
            // archivados -- para no tener que entrar manualmente a la carpeta en
            // disco a buscar los 3 archivos por separado.
            grupo.MapGet("/{idFactura:int}/paquete", async (int idFactura, IFacturaRepository facturaRepo, IArchivoDocumentoService archivos) =>
            {
                var historico = await facturaRepo.ObtenerHistoricoFacturaPorIdAsync(idFactura);
                if (historico is null) return Results.NotFound();

                if (string.IsNullOrWhiteSpace(historico.DocumentoPdf) || !archivos.Existe(historico.DocumentoPdf) ||
                    string.IsNullOrWhiteSpace(historico.DocumentoXml) || !archivos.Existe(historico.DocumentoXml) ||
                    string.IsNullOrWhiteSpace(historico.DocumentoRespuesta) || !archivos.Existe(historico.DocumentoRespuesta))
                {
                    return Results.Problem("Los archivos de esta factura todavía no están disponibles (PDF/XML/Respuesta).", statusCode: 409);
                }

                var pdf = await archivos.LeerAsync(historico.DocumentoPdf);
                var xml = await archivos.LeerAsync(historico.DocumentoXml);
                var respuesta = await archivos.LeerAsync(historico.DocumentoRespuesta);

                var nombreBase = $"Factura_{historico.Clave ?? historico.Consecutivo ?? idFactura.ToString()}";
                var zip = PaqueteDocumentoHelper.Comprimir(nombreBase, pdf, xml, respuesta);
                return Results.File(zip, "application/zip", $"{nombreBase}.zip");
            });
        }
    }
}
