namespace SilexCore.Domain.Interfaces.Infraestructura.Services;

// Responsabilidad separada de I*ReporteService (que genera el PDF al vuelo para
// vista previa, sin efectos secundarios): este servicio escribe a disco y sabe
// leer/comprobar lo ya escrito, usando la misma convención de ruta por negocio
// que InvoicingService ya usa para XML/Respuesta.
public interface IArchivoDocumentoService
{
    // Guarda el PDF bajo "{rutaBaseNegocio}/Pdf/{tipoDocumento}/{mes-año}/{nombreBase}.pdf"
    // y devuelve la ruta resultante EN LA MISMA CONVENCIÓN que ya se guarda en
    // DocumentoXml/DocumentoRespuesta (absoluta, estilo Windows) -- lista para
    // persistir tal cual en la base de datos.
    Task<string> GuardarPdfAsync(int idEntidad, string tipoDocumento, string nombreBase, byte[] contenido);

    // rutaAlmacenada es la ruta tal como vive en la base de datos -- se traduce
    // al entorno actual antes de leer/comprobar (ver RutaDocumentoHelper).
    Task<byte[]> LeerAsync(string rutaAlmacenada);
    bool Existe(string rutaAlmacenada);
}
