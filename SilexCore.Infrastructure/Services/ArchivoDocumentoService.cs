using System.Globalization;
using Microsoft.Extensions.Configuration;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;
using SilexCore.Infrastructure.Helpers;

namespace SilexCore.Infrastructure.Services;

public class ArchivoDocumentoService(IUsuarioRepository usuarioRepo, IConfiguration configuration) : IArchivoDocumentoService
{
    private static readonly CultureInfo CulturaEspanol = new("es-CR");

    public async Task<string> GuardarPdfAsync(int idEntidad, string tipoDocumento, string nombreBase, byte[] contenido)
    {
        var rutaBaseNegocio = await usuarioRepo.ObtenerRutaBaseArchivosAsync(idEntidad) ?? string.Empty;
        var mesAnio = DateTime.Now.ToString("MMMM-yyyy", CulturaEspanol);

        // Misma convención ya usada por las rutas reales de DocumentoXml/DocumentoRespuesta
        // (rutaBaseNegocio + tipoDocumento + mes-año), con "Pdf" como segmento extra.
        var rutaAlmacenada = Path.Combine(rutaBaseNegocio, "Pdf", tipoDocumento, mesAnio, $"{nombreBase}.pdf")
            .Replace('\\', '/');

        var rutaFisica = ResolverRutaFisica(rutaAlmacenada);
        var directorio = Path.GetDirectoryName(rutaFisica);
        if (!string.IsNullOrEmpty(directorio) && !Directory.Exists(directorio))
            Directory.CreateDirectory(directorio);

        await File.WriteAllBytesAsync(rutaFisica, contenido);
        return rutaAlmacenada;
    }

    public Task<byte[]> LeerAsync(string rutaAlmacenada)
        => File.ReadAllBytesAsync(ResolverRutaFisica(rutaAlmacenada));

    public bool Existe(string rutaAlmacenada)
        => !string.IsNullOrWhiteSpace(rutaAlmacenada) && File.Exists(ResolverRutaFisica(rutaAlmacenada));

    private string ResolverRutaFisica(string rutaAlmacenada)
    {
        var almacenBase = configuration["DocumentosSettings:RutaBase"] ?? string.Empty;
        return RutaDocumentoHelper.Resolver(almacenBase, rutaAlmacenada);
    }
}
