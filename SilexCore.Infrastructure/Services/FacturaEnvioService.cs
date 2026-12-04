using Karin.InvoicingService.Client.Dtos;
using Karin.InvoicingService.Client.Enums;
using Karin.InvoicingService.Client.Interface;
using SilexCore.Domain.Dtos;
using SilexCore.Domain.Exceptions;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;
using SilexCore.Infrastructure.Helpers;

namespace SilexCore.Infrastructure.Services;

public class FacturaEnvioService(
    IInvoicingServiceClient invoicingClient,
    IFacturaRepository facturaRepo,
    IFacturaArchivoService facturaArchivoService,
    IFacturaNotificacionService facturaNotificacionService) : IFacturaEnvioService
{
    // Lo que MapearEstadoHacienda devuelve para "procesando" y cualquier estado sin respuesta definitiva.
    private const int EstadoHaciendaProcesando = 2;

    public async Task<EnviarFacturaResult> EnviarFacturaAsync(int idFactura)
    {
        var historico = await facturaRepo.ObtenerHistoricoFacturaPorIdAsync(idFactura)
            ?? throw new InvalidOperationException($"No se encontró histórico para la factura {idFactura}.");

        string? clave = historico.Clave;
        string? consecutivo = historico.Consecutivo;
        string? estado;
        string? mensaje;

        // Guardia central de idempotencia: si Hacienda ya había aceptado el
        // documento antes (llamada anterior a este método que falló en el PDF
        // o el correo), NO se vuelve a llamar a InvoicingService -- eso sería
        // reenviar a Hacienda un documento ya aceptado. Un documento
        // Pendiente-nunca-enviado y uno Pendiente-tras-una-falla son
        // indistinguibles en los datos, así que ambos caen al else y siguen el
        // flujo normal (que ya es clave-safe desde el registro).
        bool haciendaOmitida = historico.EstadoEnvio == 1 && historico.EstadoHacienda == 1;

        // Enviada pero Hacienda todavía no resolvió ("procesando"): reenviar
        // acuñaría una Clave nueva (SP_AgregarHistoricoFactura crea otra fila con
        // CodigoSeguridad+1 si ya hubo un envío) mientras la primera aún puede
        // terminar aceptada -- dos comprobantes para una misma factura. En su
        // lugar se consulta el estado y se registra sobre la misma fila.
        bool enProceso = historico.EstadoEnvio == 1 && historico.EstadoHacienda == EstadoHaciendaProcesando;

        if (haciendaOmitida)
        {
            estado = "Aceptado";
            mensaje = "La factura ya había sido aceptada por Hacienda; no se reenvía.";
        }
        else if (enProceso)
        {
            var respuestaEstado = await invoicingClient.ValidarEstadoAsync(TipoComprobante.Factura, idFactura);

            if (!respuestaEstado.IsSuccessStatusCode || respuestaEstado.Content is null)
            {
                var detalle = RefitErrorHelper.ExtraerDetalle(respuestaEstado.Error, respuestaEstado.ReasonPhrase);
                throw new ErrorExternoException(
                    "No se pudo consultar el estado de la factura en Hacienda. Intente de nuevo más tarde.",
                    $"No se pudo consultar el estado en Hacienda: {detalle}");
            }

            var consulta = respuestaEstado.Content;
            var estadoConsultado = MapearEstadoHacienda(consulta.Estado);
            if (estadoConsultado != historico.EstadoHacienda || !string.IsNullOrEmpty(consulta.RutaRespuesta))
                await facturaRepo.ActualizarEstadoHaciendaHistoricoFacturaAsync(idFactura, estadoConsultado, consulta.RutaRespuesta ?? string.Empty);

            estado = consulta.Estado;
            mensaje = estadoConsultado == EstadoHaciendaProcesando
                ? "Hacienda todavía está procesando la factura; se consultó su estado sin reenviarla."
                : consulta.Mensaje;

            historico = await facturaRepo.ObtenerHistoricoFacturaPorIdAsync(idFactura)
                ?? throw new InvalidOperationException($"No se encontró histórico para la factura {idFactura} después de consultar su estado.");
        }
        else
        {
            var response = await invoicingClient.EnviarComprobanteAsync(TipoComprobante.Factura, new ComprobanteRequest
            {
                IdDocumento = idFactura,
                NuevoConsecutivo = true
            });

            if (!response.IsSuccessStatusCode || response.Content is null)
            {
                var detalle = RefitErrorHelper.ExtraerDetalle(response.Error, response.ReasonPhrase);
                throw new ErrorExternoException(
                    "No se pudo enviar la factura a Hacienda. Intente de nuevo más tarde; si el problema persiste, contacte soporte.",
                    $"InvoicingService no pudo procesar la factura: {detalle}");
            }

            var comprobante = response.Content;
            var estadoHacienda = MapearEstadoHacienda(comprobante.Estado);
            var estadoEnvio = string.Equals(comprobante.Estado, "ErrorEnvio", StringComparison.OrdinalIgnoreCase) ? 0 : 1;

            var (rows, mensajeHistorico) = await facturaRepo.GuardarHistoricoFacturaAsync(
                idFactura,
                comprobante.Clave,
                comprobante.RutaArchivo,
                pathPdf: string.Empty,
                comprobante.RutaRespuesta,
                estadoEnvio,
                estadoHacienda);

            if (rows <= 0)
                throw new InvalidOperationException($"La factura se envió a Hacienda pero no se pudo guardar el histórico: {mensajeHistorico}");

            clave = comprobante.Clave;
            consecutivo = comprobante.Consecutivo;
            estado = comprobante.Estado;
            mensaje = comprobante.Mensaje;

            // Se recarga el histórico ya persistido -- lo que sigue (PDF/notificación)
            // depende del estado real guardado en base de datos, no de la respuesta
            // cruda de InvoicingService.
            historico = await facturaRepo.ObtenerHistoricoFacturaPorIdAsync(idFactura)
                ?? throw new InvalidOperationException($"No se encontró histórico para la factura {idFactura} después de guardar el envío.");
        }

        if (historico.EstadoHacienda != 1)
        {
            // Rechazada (o cualquier estado que no sea "aceptado"): ni PDF ni correo.
            return new EnviarFacturaResult
            {
                Clave = clave,
                Consecutivo = consecutivo,
                Estado = estado,
                Mensaje = mensaje,
                HaciendaOmitida = haciendaOmitida,
                PdfGenerado = false,
                NotificacionEnviada = false
            };
        }

        var (pdfGenerado, notificacionEnviada, detalleFallo) = await CompletarAceptacionAsync(idFactura);

        return new EnviarFacturaResult
        {
            Clave = clave,
            Consecutivo = consecutivo,
            Estado = estado,
            Mensaje = mensaje,
            HaciendaOmitida = haciendaOmitida,
            PdfGenerado = pdfGenerado,
            NotificacionEnviada = notificacionEnviada,
            DetalleFallo = detalleFallo
        };
    }

    public async Task<ValidarFacturaResult> ValidarEstadoFacturaAsync(int idFactura)
    {
        var historico = await facturaRepo.ObtenerHistoricoFacturaPorIdAsync(idFactura)
            ?? throw new InvalidOperationException($"No se encontró histórico para la factura {idFactura}.");

        var response = await invoicingClient.ValidarEstadoAsync(TipoComprobante.Factura, idFactura);

        if (!response.IsSuccessStatusCode || response.Content is null)
        {
            var detalle = RefitErrorHelper.ExtraerDetalle(response.Error, response.ReasonPhrase);
            throw new ErrorExternoException(
                "No se pudo consultar el estado de la factura en Hacienda. Intente de nuevo más tarde.",
                $"No se pudo consultar el estado en Hacienda: {detalle}");
        }

        var comprobante = response.Content;
        var estadoConsultado = MapearEstadoHacienda(comprobante.Estado);

        bool pdfGenerado = false;
        bool notificacionEnviada = false;
        string? detalleFallo = null;

        // Antes "Validar" solo mostraba el resultado en pantalla sin guardar nada --
        // un documento que Hacienda resolvía DESPUÉS del envío inicial (caso normal:
        // la cola de Hacienda tarda unos segundos) se quedaba "Pendiente" para
        // siempre en la lista, y si quedaba Aceptado nunca salía el PDF ni el
        // correo, a menos que alguien volviera a darle "Enviar" (que si pasa por
        // la rama "enProceso" sí persiste). Ahora "Validar" hace lo mismo cuando
        // encuentra un resultado distinto al guardado.
        if (historico.EstadoEnvio == 1 && (estadoConsultado != historico.EstadoHacienda || !string.IsNullOrEmpty(comprobante.RutaRespuesta)))
        {
            await facturaRepo.ActualizarEstadoHaciendaHistoricoFacturaAsync(idFactura, estadoConsultado, comprobante.RutaRespuesta ?? string.Empty);

            if (estadoConsultado == 1)
                (pdfGenerado, notificacionEnviada, detalleFallo) = await CompletarAceptacionAsync(idFactura);
        }

        return new ValidarFacturaResult
        {
            Clave = comprobante.Clave,
            Consecutivo = comprobante.Consecutivo,
            Estado = comprobante.Estado,
            Mensaje = comprobante.Mensaje,
            PdfGenerado = pdfGenerado,
            NotificacionEnviada = notificacionEnviada,
            DetalleFallo = detalleFallo
        };
    }

    private async Task<(bool PdfGenerado, bool NotificacionEnviada, string? DetalleFallo)> CompletarAceptacionAsync(int idFactura)
    {
        bool pdfGenerado = false;
        string? detalleFallo = null;
        try
        {
            await facturaArchivoService.AsegurarPdfArchivadoAsync(idFactura);
            pdfGenerado = true;
        }
        catch (Exception ex)
        {
            detalleFallo = $"No se pudo generar/archivar el PDF: {ex.Message}";
        }

        bool notificacionEnviada = false;
        if (pdfGenerado)
        {
            try
            {
                var resultadoNotificacion = await facturaNotificacionService.NotificarFacturaAsync(idFactura, forzar: false);
                notificacionEnviada = resultadoNotificacion.Enviada || resultadoNotificacion.YaNotificada;
            }
            catch (Exception ex)
            {
                detalleFallo = detalleFallo is null
                    ? $"No se pudo notificar al cliente: {ex.Message}"
                    : $"{detalleFallo} Tampoco se pudo notificar al cliente: {ex.Message}";
            }
        }

        return (pdfGenerado, notificacionEnviada, detalleFallo);
    }

    // EstadoHacienda en facturacionfacturahst: 1 = Aceptada, 3 = Rechazada, cualquier
    // otro valor se muestra como "Pendiente" en el resto del sistema (ObtenerFacturasPorNegocio,
    // etc.) -- no se inventa un tercer estado nuevo, se respeta esa convención ya existente.
    private static int MapearEstadoHacienda(string estado) => estado?.Trim().ToLowerInvariant() switch
    {
        "aceptado" => 1,
        "rechazado" => 3,
        _ => 2
    };
}
