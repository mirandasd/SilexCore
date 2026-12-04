using Karin.InvoicingService.Client.Dtos;
using Karin.InvoicingService.Client.Enums;
using Karin.InvoicingService.Client.Interface;
using SilexCore.Domain.Dtos;
using SilexCore.Domain.Exceptions;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;
using SilexCore.Infrastructure.Helpers;

namespace SilexCore.Infrastructure.Services;

public class NotaEnvioService(
    IInvoicingServiceClient invoicingClient,
    INotaRepository notaRepo,
    INotaArchivoService notaArchivoService,
    INotaNotificacionService notaNotificacionService) : INotaEnvioService
{
    // Lo que MapearEstadoHacienda devuelve para "procesando" y cualquier estado sin respuesta definitiva.
    private const int EstadoHaciendaProcesando = 2;

    public async Task<EnviarFacturaResult> EnviarNotaAsync(int idNota)
    {
        var historico = await notaRepo.ObtenerHistoricoNotaPorIdAsync(idNota)
            ?? throw new InvalidOperationException($"No se encontró histórico para la nota {idNota}.");

        string? clave = historico.Clave;
        string? consecutivo = historico.Consecutivo;
        string? estado;
        string? mensaje;

        // Mismo guardia de idempotencia que FacturaEnvioService: si Hacienda ya
        // había aceptado la nota antes (llamada anterior que falló en el PDF o el
        // correo), no se vuelve a llamar a InvoicingService -- eso reenviaría a
        // Hacienda un documento ya aceptado, con el riesgo real de duplicar el
        // consecutivo si dos clics se solapan.
        bool haciendaOmitida = historico.EstadoEnvio == 1 && historico.EstadoHacienda == 1;

        // Enviada pero Hacienda todavia no resolvio ("procesando"): reenviar acuñaria
        // un consecutivo/Clave nuevo mientras el primero aun puede terminar aceptado --
        // dos comprobantes para un mismo documento. En su lugar se consulta el estado y
        // se registra sobre la misma fila.
        bool enProceso = historico.EstadoEnvio == 1 && historico.EstadoHacienda == EstadoHaciendaProcesando;

        if (haciendaOmitida)
        {
            estado = "Aceptado";
            mensaje = "La nota ya había sido aceptada por Hacienda; no se reenvía.";
        }
        else if (enProceso)
        {
            var respuestaEstado = await invoicingClient.ValidarEstadoAsync(TipoComprobante.NotaCredito, idNota);

            if (!respuestaEstado.IsSuccessStatusCode || respuestaEstado.Content is null)
            {
                var detalle = RefitErrorHelper.ExtraerDetalle(respuestaEstado.Error, respuestaEstado.ReasonPhrase);
                throw new ErrorExternoException(
                    "No se pudo consultar el estado de la nota en Hacienda. Intente de nuevo más tarde.",
                    $"No se pudo consultar el estado en Hacienda: {detalle}");
            }

            var consulta = respuestaEstado.Content;
            var estadoConsultado = MapearEstadoHacienda(consulta.Estado);
            if (estadoConsultado != historico.EstadoHacienda || !string.IsNullOrEmpty(consulta.RutaRespuesta))
                await notaRepo.ActualizarEstadoHaciendaHistoricoNotaAsync(idNota, estadoConsultado, consulta.RutaRespuesta ?? string.Empty);

            estado = consulta.Estado;
            mensaje = estadoConsultado == EstadoHaciendaProcesando
                ? "Hacienda todavía está procesando la nota; se consultó su estado sin reenviar."
                : consulta.Mensaje;

            historico = await notaRepo.ObtenerHistoricoNotaPorIdAsync(idNota)
                ?? throw new InvalidOperationException($"No se encontró histórico para la nota {idNota} después de consultar su estado.");
        }
        else
        {
            // NuevoConsecutivo=true: primer envío -- genera y guarda la Clave, igual
            // que FacturaEnvioService.
            var response = await invoicingClient.EnviarComprobanteAsync(TipoComprobante.NotaCredito, new ComprobanteRequest
            {
                IdDocumento = idNota,
                NuevoConsecutivo = true
            });

            if (!response.IsSuccessStatusCode || response.Content is null)
            {
                var detalle = RefitErrorHelper.ExtraerDetalle(response.Error, response.ReasonPhrase);
                throw new ErrorExternoException(
                    "No se pudo enviar la nota de crédito a Hacienda. Intente de nuevo más tarde; si el problema persiste, contacte soporte.",
                    $"InvoicingService no pudo procesar la nota: {detalle}");
            }

            var comprobante = response.Content;
            var estadoHaciendaNuevo = MapearEstadoHacienda(comprobante.Estado);
            var estadoEnvio = string.Equals(comprobante.Estado, "ErrorEnvio", StringComparison.OrdinalIgnoreCase) ? 0 : 1;

            var (rows, mensajeHistorico) = await notaRepo.GuardarHistoricoNotaAsync(
                idNota,
                comprobante.Clave,
                comprobante.RutaArchivo,
                pathPdf: string.Empty,
                comprobante.RutaRespuesta,
                estadoEnvio,
                estadoHaciendaNuevo);

            if (rows <= 0)
                throw new InvalidOperationException($"La nota se envió a Hacienda pero no se pudo guardar el histórico: {mensajeHistorico}");

            clave = comprobante.Clave;
            consecutivo = comprobante.Consecutivo;
            estado = comprobante.Estado;
            mensaje = comprobante.Mensaje;

            historico = await notaRepo.ObtenerHistoricoNotaPorIdAsync(idNota)
                ?? throw new InvalidOperationException($"No se encontró histórico para la nota {idNota} después de guardar el envío.");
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

        var (pdfGenerado, notificacionEnviada, detalleFallo) = await CompletarAceptacionAsync(idNota);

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

    public async Task<ValidarFacturaResult> ValidarEstadoNotaAsync(int idNota)
    {
        var historico = await notaRepo.ObtenerHistoricoNotaPorIdAsync(idNota)
            ?? throw new InvalidOperationException($"No se encontró histórico para la nota {idNota}.");

        var response = await invoicingClient.ValidarEstadoAsync(TipoComprobante.NotaCredito, idNota);

        if (!response.IsSuccessStatusCode || response.Content is null)
        {
            var detalle = RefitErrorHelper.ExtraerDetalle(response.Error, response.ReasonPhrase);
            throw new ErrorExternoException(
                "No se pudo consultar el estado de la nota en Hacienda. Intente de nuevo más tarde.",
                $"No se pudo consultar el estado en Hacienda: {detalle}");
        }

        var comprobante = response.Content;
        var estadoConsultado = MapearEstadoHacienda(comprobante.Estado);

        bool pdfGenerado = false;
        bool notificacionEnviada = false;
        string? detalleFallo = null;

        // Mismo fix que FacturaEnvioService.ValidarEstadoFacturaAsync: antes
        // "Validar" solo mostraba el resultado en pantalla sin guardar nada --
        // una nota que Hacienda resolvía DESPUÉS del envío inicial se quedaba
        // "Pendiente" para siempre en la lista, y si quedaba Aceptada nunca
        // salía el PDF ni el correo.
        if (historico.EstadoEnvio == 1 && (estadoConsultado != historico.EstadoHacienda || !string.IsNullOrEmpty(comprobante.RutaRespuesta)))
        {
            await notaRepo.ActualizarEstadoHaciendaHistoricoNotaAsync(idNota, estadoConsultado, comprobante.RutaRespuesta ?? string.Empty);

            if (estadoConsultado == 1)
                (pdfGenerado, notificacionEnviada, detalleFallo) = await CompletarAceptacionAsync(idNota);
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

    private async Task<(bool PdfGenerado, bool NotificacionEnviada, string? DetalleFallo)> CompletarAceptacionAsync(int idNota)
    {
        bool pdfGenerado = false;
        string? detalleFallo = null;
        try
        {
            await notaArchivoService.AsegurarPdfArchivadoAsync(idNota);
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
                var resultadoNotificacion = await notaNotificacionService.NotificarNotaAsync(idNota, forzar: false);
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

    // Misma convención que FacturaEnvioService: 1 = Aceptada, 3 = Rechazada, cualquier
    // otro valor se muestra como "Pendiente".
    private static int MapearEstadoHacienda(string estado) => estado?.Trim().ToLowerInvariant() switch
    {
        "aceptado" => 1,
        "rechazado" => 3,
        _ => 2
    };
}
