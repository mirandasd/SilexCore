using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Services;

// Mismo propósito que IFacturaNotificacionService: el destinatario es el
// correo real del proveedor (emisor del documento, guardado en sw_cliente) --
// correoOverride existe por consistencia con el resto de la familia, no
// porque haya un botón para usarlo hoy.
public interface IRecepcionNotificacionService
{
    Task<NotificarFacturaResult> NotificarRecepcionAsync(int idRecepcionDocumento, bool forzar, string? correoOverride = null);
}
