using System.IO.Compression;

namespace SilexCore.Infrastructure.Helpers;

// Arma un .zip en memoria con el PDF + XML + Respuesta de Hacienda de un
// documento ya archivado -- para que la persona que lo necesita (ej. para
// enviarlo a contabilidad) no tenga que descargar los 3 archivos por
// separado ni entrar manualmente a la carpeta donde se guardan en disco.
public static class PaqueteDocumentoHelper
{
    public static byte[] Comprimir(string nombreBase, byte[] pdf, byte[] xml, byte[] respuesta)
    {
        using var memoria = new MemoryStream();
        using (var zip = new ZipArchive(memoria, ZipArchiveMode.Create, leaveOpen: true))
        {
            AgregarEntrada(zip, $"{nombreBase}.pdf", pdf);
            AgregarEntrada(zip, $"Documento_{nombreBase}.xml", xml);
            AgregarEntrada(zip, $"Respuesta_{nombreBase}.xml", respuesta);
        }
        return memoria.ToArray();
    }

    private static void AgregarEntrada(ZipArchive zip, string nombre, byte[] contenido)
    {
        var entrada = zip.CreateEntry(nombre, CompressionLevel.Optimal);
        using var flujo = entrada.Open();
        flujo.Write(contenido, 0, contenido.Length);
    }
}
