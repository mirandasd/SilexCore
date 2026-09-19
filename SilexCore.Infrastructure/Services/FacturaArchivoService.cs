using SilexCore.Domain.Dtos;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;

namespace SilexCore.Infrastructure.Services;

public class FacturaArchivoService(
    IFacturaRepository facturaRepo,
    IArchivoDocumentoService archivoService,
    IFacturaReporteService facturaReporteService) : IFacturaArchivoService
{
    public async Task<AsegurarPdfResult> AsegurarPdfArchivadoAsync(int idFactura)
    {
        var historico = await facturaRepo.ObtenerHistoricoFacturaPorIdAsync(idFactura)
            ?? throw new InvalidOperationException($"No se encontró histórico para la factura {idFactura}.");

        // Idempotente: nunca se recalcula la ruta del PDF ni se regenera si ya
        // existe en disco -- es un documento legal archivado, no una vista previa.
        if (archivoService.Existe(historico.DocumentoPdf ?? string.Empty))
            return new AsegurarPdfResult { Generado = false, RutaPdf = historico.DocumentoPdf };

        var reporte = await facturaReporteService.GenerarReporteAsync(idFactura, "pdf")
            ?? throw new InvalidOperationException($"No se pudo generar el PDF de la factura {idFactura}.");

        var nombreBase = $"Documento_{historico.Clave}";
        var rutaGuardada = await archivoService.GuardarPdfAsync(historico.IdEntidad, "Factura", nombreBase, reporte.Contenido);

        var (rows, mensaje) = await facturaRepo.ActualizarPdfHistoricoFacturaAsync(idFactura, rutaGuardada);
        if (rows <= 0)
            throw new InvalidOperationException($"El PDF se generó pero no se pudo guardar la ruta en la base de datos: {mensaje}");

        return new AsegurarPdfResult { Generado = true, RutaPdf = rutaGuardada };
    }
}
