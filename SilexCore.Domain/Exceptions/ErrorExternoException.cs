namespace SilexCore.Domain.Exceptions;

// Para errores de servicios externos (InvoicingService, etc.) donde el detalle
// técnico crudo (código HTTP, headers, JSON de error de otro sistema) no le
// sirve a quien factura, pero SÍ debe quedar completo en la bitácora para
// poder diagnosticar después. `Message` (heredado de Exception) lleva el
// detalle técnico completo -- lo sigue usando cualquier código que no conozca
// este tipo (ej. la bitácora, que ya usaba `ex.Message` antes de esto).
// `MensajeUsuario` es lo que se le muestra a la persona en el toast.
public class ErrorExternoException(string mensajeUsuario, string detalleTecnico) : Exception(detalleTecnico)
{
    public string MensajeUsuario { get; } = mensajeUsuario;
}

public static class ExceptionExtensions
{
    // Los endpoints deben usar esto (no ex.Message directamente) al armar la
    // respuesta para el cliente. Para cualquier excepción que NO sea
    // ErrorExternoException (ej. las validaciones de negocio ya escritas en
    // lenguaje claro, como "Falta el archivo... para poder notificar"), el
    // mensaje ya es apto para mostrarse tal cual -- no hace falta un tipo especial.
    public static string MensajeParaUsuario(this Exception ex) =>
        ex is ErrorExternoException externo ? externo.MensajeUsuario : ex.Message;
}
