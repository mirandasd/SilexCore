using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Services;

// Envía al cliente el correo con PDF/XML/Respuesta adjuntos. Sin dependencia de
// IInvoicingServiceClient -- estructuralmente no puede tocar a Hacienda, que es
// justo lo que garantiza "Reenviar notificación" (forzar=true): reintenta solo
// el correo, sin arriesgarse a reenviar nada a Hacienda.
public interface IFacturaNotificacionService
{
    // forzar=false (usado por el flujo normal de envío/reintento): si ya se
    // notificó antes, no hace nada (YaNotificada=true, no es un error).
    // forzar=true (botón "Reenviar notificación"): reenvía sin importar si ya
    // se había notificado.
    Task<NotificarFacturaResult> NotificarFacturaAsync(int idFactura, bool forzar, string? correoOverride = null);
}
