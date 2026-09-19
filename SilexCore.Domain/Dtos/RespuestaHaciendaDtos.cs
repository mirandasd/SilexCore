namespace SilexCore.Domain.Dtos;

// Lo que Hacienda respondió sobre un documento ya enviado, leído del XML de
// respuesta (MensajeHacienda) guardado en disco. `Mensaje` es el DetalleMensaje
// de Hacienda tal cual (incluye el motivo exacto de un rechazo); cuando todavía
// no hay respuesta que leer, trae una explicación de por qué.
public record RespuestaHaciendaResult
{
    // true = se leyó el archivo de respuesta de Hacienda.
    public bool Disponible { get; init; }
    // Aceptado | Aceptado parcialmente | Rechazado | Pendiente | Sin enviar
    public string Estado { get; init; } = "Pendiente";
    public string? Clave { get; init; }
    public string? Mensaje { get; init; }
    public string? Fecha { get; init; }
}
