using System.Text.RegularExpressions;

namespace SilexCore.Infrastructure.Helpers;

public static partial class CorreoHelper
{
    // Mismo patrón que valida silex-app y que usa SP_ObtenerReceptorXml antes de
    // escribir <CorreoElectronico> en el XML (Hacienda rechaza el comprobante si
    // el elemento viene y no cumple el formato).
    [GeneratedRegex(@"^[^@\s]+@[^@\s.]+(\.[^@\s.]+)+$")]
    private static partial Regex PatronCorreo();

    public static bool EsValido(string? correo)
        => !string.IsNullOrWhiteSpace(correo) && PatronCorreo().IsMatch(correo.Trim());
}
