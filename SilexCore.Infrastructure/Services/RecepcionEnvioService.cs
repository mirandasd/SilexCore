using Karin.InvoicingService.Client.Dtos;
using Karin.InvoicingService.Client.Enums;
using Karin.InvoicingService.Client.Interface;
using SilexCore.Domain.Dtos;
using SilexCore.Domain.Exceptions;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;
using SilexCore.Infrastructure.Helpers;

namespace SilexCore.Infrastructure.Services;

public class RecepcionEnvioService(
    IInvoicingServiceClient invoicingClient,
    IRecepcionRepository recepcionRepo,
    IRecepcionArchivoService recepcionArchivoService,
    IRecepcionNotificacionService recepcionNotificacionService) : IRecepcionEnvioService
{
    // Lo que MapearEstadoHacienda devuelve para "procesando" y cualquier estado sin respuesta definitiva.
    private const int EstadoHaciendaProcesando = 2;

    public async Task<EnviarFacturaResult> EnviarRecepcionAsync(int idRecepcionDocumento)
    {
        var historico = await recepcionRepo.ObtenerHistoricoRecepcionPorIdAsync(idRecepcionDocumento)
            ?? throw new InvalidOperationException($"No se encontró histórico para la recepción {idRecepcionDocumento}.");

        string? clave = historico.ClaveDocumento;
        string? consecutivo = historico.Consecutivo;
        string? estado;
        string? mensaje;

        // Mismo guardia de idempotencia que FacturaEnvioService: si Hacienda ya
        // había confirmado la recepción antes (llamada anterior que falló en el
        // PDF o el correo), no se vuelve a llamar a InvoicingService -- eso
        // reenviaría a Hacienda un documento ya aceptado.
        bool haciendaOmitida = historico.EstadoEnvio == 1 && historico.EstadoHacienda == 1;

        // Enviada pero Hacienda todavia no resolvio ("procesando"): reenviar acuñaria
        // un consecutivo/Clave nuevo mientras el primero aun puede terminar aceptado --
        // dos comprobantes para un mismo documento. En su lugar se consulta el estado y
        // se registra sobre la misma fila.
        bool enProceso = historico.EstadoEnvio == 1 && historico.EstadoHacienda == EstadoHaciendaProcesando;

        if (haciendaOmitida)
        {
            estado = "Aceptado";
            mensaje = "La recepción ya había sido aceptada por Hacienda; no se reenvía.";
        }
        else if (enProceso)
        {
            var respuestaEstado = await invoicingClient.ValidarEstadoAsync(TipoComprobante.MensajeReceptor, idRecepcionDocumento);

            if (!respuestaEstado.IsSuccessStatusCode || respuestaEstado.Content is null)
            {
                var detalle = RefitErrorHelper.ExtraerDetalle(respuestaEstado.Error, respuestaEstado.ReasonPhrase);
                throw new ErrorExternoException(
                    "No se pudo consultar el estado de la recepción en Hacienda. Intente de nuevo más tarde.",
                    $"No se pudo consultar el estado en Hacienda: {detalle}");
            }

            var consulta = respuestaEstado.Content;
            var estadoConsultado = MapearEstadoHacienda(consulta.Estado);
            if (estadoConsultado != historico.EstadoHacienda || !string.IsNullOrEmpty(consulta.RutaRespuesta))
                await recepcionRepo.ActualizarEstadoHaciendaHistoricoRecepcionAsync(idRecepcionDocumento, estadoConsultado, consulta.RutaRespuesta ?? string.Empty);

            estado = consulta.Estado;
            mensaje = estadoConsultado == EstadoHaciendaProcesando
                ? "Hacienda todavía está procesando la recepción; se consultó su estado sin reenviar."
                : consulta.Mensaje;

            historico = await recepcionRepo.ObtenerHistoricoRecepcionPorIdAsync(idRecepcionDocumento)
                ?? throw new InvalidOperationException($"No se encontró histórico para la recepción {idRecepcionDocumento} después de consultar su estado.");
        }
        else
        {
            var response = await invoicingClient.EnviarComprobanteAsync(TipoComprobante.MensajeReceptor, new ComprobanteRequest
            {
                IdDocumento = idRecepcionDocumento,
                NuevoConsecutivo = true
            });

            if (!response.IsSuccessStatusCode || response.Content is null)
            {
                var detalle = RefitErrorHelper.ExtraerDetalle(response.Error, response.ReasonPhrase);
                throw new ErrorExternoException(
                    "No se pudo enviar la recepción a Hacienda. Intente de nuevo más tarde; si el problema persiste, contacte soporte.",
                    $"InvoicingService no pudo procesar la recepción: {detalle}");
            }

            var comprobante = response.Content;
            var estadoHaciendaNuevo = MapearEstadoHacienda(comprobante.Estado);
            var estadoEnvio = string.Equals(comprobante.Estado, "ErrorEnvio", StringComparison.OrdinalIgnoreCase) ? 0 : 1;

            // A diferencia de factura/nota, el historial de recepción guarda el
            // Consecutivo propio del mensaje receptor -- la Clave que trae el
            // comprobante es la del documento del emisor que se está confirmando,
            // no una clave nueva de este mensaje.
            var (rows, mensajeHistorico) = await recepcionRepo.GuardarHistoricoRecepcionAsync(
                idRecepcionDocumento,
                comprobante.Consecutivo,
                comprobante.RutaArchivo,
                pathPdf: string.Empty,
                comprobante.RutaRespuesta,
                estadoEnvio,
                estadoHaciendaNuevo);

            if (rows <= 0)
                throw new InvalidOperationException($"La recepción se envió a Hacienda pero no se pudo guardar el histórico: {mensajeHistorico}");

            clave = comprobante.Clave;
            consecutivo = comprobante.Consecutivo;
            estado = comprobante.Estado;
            mensaje = comprobante.Mensaje;

            historico = await recepcionRepo.ObtenerHistoricoRecepcionPorIdAsync(idRecepcionDocumento)
                ?? throw new InvalidOperationException($"No se encontró histórico para la recepción {idRecepcionDocumento} después de guardar el envío.");
        }

        if (historico.EstadoHacienda != 1)
        {
            // Rechazada/parcial (o cualquier estado que no sea "aceptado"): ni PDF ni correo.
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

        var (pdfGenerado, notificacionEnviada, detalleFallo) = await CompletarAceptacionAsync(idRecepcionDocumento);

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

    public async Task<ValidarFacturaResult> ValidarEstadoRecepcionAsync(int idRecepcionDocumento)
    {
        var historico = await recepcionRepo.ObtenerHistoricoRecepcionPorIdAsync(idRecepcionDocumento)
            ?? throw new InvalidOperationException($"No se encontró histórico para la recepción {idRecepcionDocumento}.");

        var response = await invoicingClient.ValidarEstadoAsync(TipoComprobante.MensajeReceptor, idRecepcionDocumento);

        if (!response.IsSuccessStatusCode || response.Content is null)
        {
            var detalle = RefitErrorHelper.ExtraerDetalle(response.Error, response.ReasonPhrase);
            throw new ErrorExternoException(
                "No se pudo consultar el estado de la recepción en Hacienda. Intente de nuevo más tarde.",
                $"No se pudo consultar el estado en Hacienda: {detalle}");
        }

        var comprobante = response.Content;
        var estadoConsultado = MapearEstadoHacienda(comprobante.Estado);

        bool pdfGenerado = false;
        bool notificacionEnviada = false;
        string? detalleFallo = null;

        // Mismo fix que FacturaEnvioService.ValidarEstadoFacturaAsync: antes
        // "Validar" solo mostraba el resultado en pantalla sin guardar nada --
        // una recepción que Hacienda resolvía DESPUÉS del envío inicial se
        // quedaba "Pendiente" para siempre en la lista, y si quedaba Aceptada
        // nunca salía el PDF ni el correo a cuentas por pagar.
        if (historico.EstadoEnvio == 1 && (estadoConsultado != historico.EstadoHacienda || !string.IsNullOrEmpty(comprobante.RutaRespuesta)))
        {
            await recepcionRepo.ActualizarEstadoHaciendaHistoricoRecepcionAsync(idRecepcionDocumento, estadoConsultado, comprobante.RutaRespuesta ?? string.Empty);

            if (estadoConsultado == 1)
                (pdfGenerado, notificacionEnviada, detalleFallo) = await CompletarAceptacionAsync(idRecepcionDocumento);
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

    private async Task<(bool PdfGenerado, bool NotificacionEnviada, string? DetalleFallo)> CompletarAceptacionAsync(int idRecepcionDocumento)
    {
        bool pdfGenerado = false;
        string? detalleFallo = null;
        try
        {
            await recepcionArchivoService.AsegurarPdfArchivadoAsync(idRecepcionDocumento);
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
                var resultadoNotificacion = await recepcionNotificacionService.NotificarRecepcionAsync(idRecepcionDocumento, forzar: false);
                notificacionEnviada = resultadoNotificacion.Enviada || resultadoNotificacion.YaNotificada;
            }
            catch (Exception ex)
            {
                detalleFallo = detalleFallo is null
                    ? $"No se pudo notificar a cuentas por pagar: {ex.Message}"
                    : $"{detalleFallo} Tampoco se pudo notificar a cuentas por pagar: {ex.Message}";
            }
        }

        return (pdfGenerado, notificacionEnviada, detalleFallo);
    }

    // Misma convención que FacturaEnvioService: 1 = Aceptada, 3 = Rechazada, cualquier
    // otro valor se muestra como "Pendiente".
    private static int MapearEstadoHacienda(string estado) => estado?.Trim().ToLowerInvariant() switch
    {
        "aceptado" => 1,
        "rechazado" => 3,
        _ => 2
    };
}
