namespace SilexCore.Infrastructure.Helpers;

// Copia adaptada de InvoicingService.Api/Helpers/RutaCertificadoHelper.cs -- mismo
// problema: las rutas de documentos (XML/Respuesta/Pdf) se guardan como rutas
// absolutas de Windows ("C:\xampp\htdocs\...", heredado de 10 años de convención
// manual), que en Docker (Linux) no significan nada. Se toma solo la parte de la
// ruta que va DESPUÉS de "htdocs/" y se combina con la base configurada para el
// entorno actual (DocumentosSettings:RutaBase): "C:\xampp\htdocs\" en desarrollo
// local, "/app/documentos" en Docker (bind mount al mismo "C:\xampp\htdocs" real
// -- ver SilexCore-Deploy/docker-compose.yml).
//
// A diferencia de RutaCertificadoHelper (que recibe carpeta y archivo por
// separado), acá la ruta guardada YA incluye el nombre de archivo completo
// (mismo formato que DocumentoXml/DocumentoPdf/DocumentoRespuesta en
// facturacionfacturahst), así que solo hace falta un argumento.
public static class RutaDocumentoHelper
{
    public static string Resolver(string almacenBase, string rutaAlmacenada)
    {
        const string marcador = "htdocs/";
        var normalizada = (rutaAlmacenada ?? string.Empty).Replace('\\', '/');
        var idx = normalizada.IndexOf(marcador, StringComparison.OrdinalIgnoreCase);
        var relativa = idx >= 0 ? normalizada[(idx + marcador.Length)..] : normalizada;

        return Path.Combine(almacenBase, relativa);
    }
}
