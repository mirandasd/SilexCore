#nullable disable
using FluentValidation;
using SilexCore.Infrastructure.Helpers;

namespace SilexCore.Api.Validators;

// Reglas que se repiten en varios modelos. Los límites de largo salen de las
// columnas reales de la base (con sql_mode estricto, un texto más largo que la
// columna hace fallar el INSERT con un error genérico -- acá se rechaza antes,
// con un mensaje que la persona puede entender).
public static class ReglasComunes
{
    // Mismo patrón que valida silex-app, CorreoHelper y SP_ObtenerReceptorXml.
    public static IRuleBuilderOptions<T, string?> CorreoValido<T>(this IRuleBuilder<T, string?> regla, string nombre = "correo")
        => regla.Must(c => CorreoHelper.EsValido(c)).WithMessage($"El {nombre} no tiene un formato válido (ej. nombre@dominio.com).");

    // Texto obligatorio con largo máximo.
    public static IRuleBuilderOptions<T, string?> Requerido<T>(this IRuleBuilder<T, string?> regla, string nombre, int maximo)
        => regla
            .Must(v => !string.IsNullOrWhiteSpace(v)).WithMessage($"Falta {EnMinuscula(nombre)}.")
            .Must(v => v is null || v.Length <= maximo).WithMessage($"{nombre} no puede superar los {maximo} caracteres.");

    // "La actividad comercial" -> "la actividad comercial": el mensaje "Falta ..." sirve para cualquier género.
    private static string EnMinuscula(string nombre) => nombre.Length == 0 ? nombre : char.ToLowerInvariant(nombre[0]) + nombre[1..];

    // Texto opcional: si viene, respeta el largo máximo.
    public static IRuleBuilderOptions<T, string?> Opcional<T>(this IRuleBuilder<T, string?> regla, string nombre, int maximo)
        => regla.Must(v => v is null || v.Length <= maximo).WithMessage($"{nombre} no puede superar los {maximo} caracteres.");

    // Código CABYS de Hacienda: 13 dígitos.
    public static IRuleBuilderOptions<T, string?> CodigoCabys<T>(this IRuleBuilder<T, string?> regla)
        => regla.Must(c => c is not null && c.Length == 13 && c.All(char.IsAsciiDigit))
                .WithMessage("El código CABYS debe tener exactamente 13 dígitos.");
}
