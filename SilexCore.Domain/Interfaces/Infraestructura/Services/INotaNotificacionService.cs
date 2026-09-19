using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Services;

// Mismo propósito que IFacturaNotificacionService: envía al cliente el correo
// con PDF/XML/Respuesta adjuntos de una nota de crédito/débito. El destinatario
// es el mismo cliente de la factura que la nota referencia.
public interface INotaNotificacionService
{
    Task<NotificarFacturaResult> NotificarNotaAsync(int idNota, bool forzar, string? correoOverride = null);
}
