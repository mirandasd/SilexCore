using System.Text.Json;
using System.Text.Json.Serialization;
using Refit;

namespace SilexCore.Infrastructure.Helpers;

// Antes cada servicio (FacturaEnvioService, NotaEnvioService, etc.) usaba
// `response.Error?.Message` como el "detalle" del error -- pero eso es el
// mensaje GENÉRICO de Refit ("Response status code does not indicate
// success: 500 (Internal Server Error)."), no el error real que devolvió el
// servicio. El cuerpo real de la respuesta (con el mensaje de verdad, ej.
// desde InvoicingService una vez que tiene su propio exception handler) vive
// en `response.Error.Content` -- Refit lo captura tal cual, pero nadie lo
// leía. Este helper lo intenta parsear primero y solo cae al mensaje
// genérico de Refit si el cuerpo no es JSON o no trae nada útil (ej. un
// fallo de red puro, sin respuesta HTTP real de por medio).
public static class RefitErrorHelper
{
    private record ErrorBody(
        [property: JsonPropertyName("mensaje")] string? Mensaje,
        [property: JsonPropertyName("message")] string? Message,
        // AuthService (ej. /changePassword) devuelve el mensaje genérico "No se pudo
        // cambiar la contraseña." en `mensaje` y el motivo real (ej. "Passwords must
        // have at least one non alphanumeric character") en este arreglo -- sin
        // leerlo, la persona nunca sabe qué regla de la contraseña le falló.
        [property: JsonPropertyName("errores")] IReadOnlyList<string>? Errores);

    public static string ExtraerDetalle(ApiExceptionBase? error, string? reasonPhrase)
    {
        // El cuerpo crudo de la respuesta (con el mensaje real) solo vive en la
        // subclase concreta ApiException -- ApiExceptionBase no lo expone.
        if (error is ApiException apiError && !string.IsNullOrWhiteSpace(apiError.Content))
        {
            try
            {
                var cuerpo = JsonSerializer.Deserialize<ErrorBody>(apiError.Content, new JsonSerializerOptions { PropertyNameCaseInsensitive = true });
                var detalle = cuerpo?.Errores is { Count: > 0 } ? string.Join(" ", cuerpo.Errores) : null;

                if (!string.IsNullOrWhiteSpace(cuerpo?.Mensaje))
                    return detalle is null ? cuerpo.Mensaje : $"{cuerpo.Mensaje} {detalle}";
                if (!string.IsNullOrWhiteSpace(cuerpo?.Message)) return cuerpo.Message;
                if (detalle is not null) return detalle;
            }
            catch (JsonException)
            {
                // El cuerpo no era JSON (ej. una página de error de IIS/nginx) -- seguir al fallback.
            }
        }

        return error?.Message ?? reasonPhrase ?? "Error desconocido";
    }
}
