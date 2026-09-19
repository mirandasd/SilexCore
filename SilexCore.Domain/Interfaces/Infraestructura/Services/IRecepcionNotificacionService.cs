using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Services;

// Mismo propósito que IFacturaNotificacionService, pero el destinatario no es
// un cliente externo: es el correo interno de cuentas por pagar
// (NotificacionesSettings:CorreoCuentasPorPagar) -- correoOverride existe por
// consistencia con el resto de la familia, no porque haya un botón para usarlo hoy.
public interface IRecepcionNotificacionService
{
    Task<NotificarFacturaResult> NotificarRecepcionAsync(int idRecepcionDocumento, bool forzar, string? correoOverride = null);
}
