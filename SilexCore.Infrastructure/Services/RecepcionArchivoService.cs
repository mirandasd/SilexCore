using SilexCore.Domain.Dtos;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;

namespace SilexCore.Infrastructure.Services;

public class RecepcionArchivoService(
    IRecepcionRepository recepcionRepo,
    IArchivoDocumentoService archivoService,
    IRecepcionReporteService recepcionReporteService) : IRecepcionArchivoService
{
    public async Task<AsegurarPdfResult> AsegurarPdfArchivadoAsync(int idRecepcionDocumento)
    {
        var historico = await recepcionRepo.ObtenerHistoricoRecepcionPorIdAsync(idRecepcionDocumento)
            ?? throw new InvalidOperationException($"No se encontró histórico para la recepción {idRecepcionDocumento}.");

        if (archivoService.Existe(historico.DocumentoPdf ?? string.Empty))
            return new AsegurarPdfResult { Generado = false, RutaPdf = historico.DocumentoPdf };

        var reporte = await recepcionReporteService.GenerarReporteAsync(idRecepcionDocumento, "pdf")
            ?? throw new InvalidOperationException($"No se pudo generar el PDF de la recepción {idRecepcionDocumento}.");

        // A diferencia de Factura/Nota (que solo usan su propia Clave), Recepción
        // lleva la clave del documento del emisor + el consecutivo propio del
        // mensaje receptor -- mismo criterio ya documentado para el archivo XML.
        var nombreBase = $"Documento_{historico.ClaveDocumento}-{historico.Consecutivo}";
        var rutaGuardada = await archivoService.GuardarPdfAsync(historico.IdEntidad, "Recepcion", nombreBase, reporte.Contenido);

        var (rows, mensaje) = await recepcionRepo.ActualizarPdfHistoricoRecepcionAsync(idRecepcionDocumento, rutaGuardada);
        if (rows <= 0)
            throw new InvalidOperationException($"El PDF se generó pero no se pudo guardar la ruta en la base de datos: {mensaje}");

        return new AsegurarPdfResult { Generado = true, RutaPdf = rutaGuardada };
    }
}
