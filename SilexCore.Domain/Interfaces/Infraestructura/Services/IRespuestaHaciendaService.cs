using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Services;

// Solo lectura de la respuesta de Hacienda ya guardada (no consulta a Hacienda --
// para eso está Validar): sirve para que la persona vea rápido por qué un
// documento fue rechazado.
public interface IRespuestaHaciendaService
{
    Task<RespuestaHaciendaResult> ObtenerFacturaAsync(int idFactura);
    Task<RespuestaHaciendaResult> ObtenerNotaAsync(int idNota);
    Task<RespuestaHaciendaResult> ObtenerRecepcionAsync(int idRecepcionDocumento);
}
