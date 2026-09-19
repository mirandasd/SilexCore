using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Services;

public interface IMensajeriaService
{
    Task EnviarNotificacionConAdjuntosAsync(string destinatario, string asunto, string cuerpo, IReadOnlyList<AdjuntoNotificacion> adjuntos);
}
