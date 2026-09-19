using Karin.MessagingService.Client.Dtos;
using Karin.MessagingService.Client.Interface;
using SilexCore.Domain.Dtos;
using SilexCore.Domain.Interfaces.Infraestructura.Services;

namespace SilexCore.Infrastructure.Services;

public class MensajeriaService(IMessagingServiceClient messagingServiceClient) : IMensajeriaService
{
    public Task EnviarNotificacionConAdjuntosAsync(string destinatario, string asunto, string cuerpo, IReadOnlyList<AdjuntoNotificacion> adjuntos)
    {
        var adjuntosRequest = adjuntos
            .Select(a => new AdjuntoRequest(a.NombreArchivo, Convert.ToBase64String(a.Contenido), a.ContentType))
            .ToList();

        return messagingServiceClient.SendMessageAsync(
            new CreateMessageRequest("SilexCore", destinatario, asunto, cuerpo, adjuntosRequest));
    }
}
