using MySql.Data.MySqlClient;

namespace SilexCore.Api.ErrorHandling;

public static class ErroresHttp
{
    // Número de error de MySQL/MariaDB para `SIGNAL SQLSTATE '45000'` (ER_SIGNAL_EXCEPTION).
    private const int ErSignalException = 1644;

    // Los procedimientos almacenados de este sistema rechazan una operación con SIGNAL y un mensaje
    // pensado para la persona ("Ya existe otro cliente con esa identificación...", "El código ya
    // existe"). No es un fallo del sistema: se responde 400 con ese mensaje, en vez del error interno
    // genérico, y no se registra como error. Devuelve null si la excepción es otra cosa.
    public static string? MensajeDeReglaDeNegocio(Exception excepcion)
        => excepcion is MySqlException { Number: ErSignalException } signal && !string.IsNullOrWhiteSpace(signal.Message)
            ? signal.Message
            : null;
}
