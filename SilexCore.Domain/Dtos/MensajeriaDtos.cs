namespace SilexCore.Domain.Dtos;

// Tipo de dominio propio de SilexCore -- no el DTO de Refit de Karin.MessagingService.Client,
// para no filtrar ese paquete hacia el Domain.
public record AdjuntoNotificacion(string NombreArchivo, byte[] Contenido, string ContentType);
