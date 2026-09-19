using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Services;

// Se asegura de que el PDF de una factura ya aceptada por Hacienda exista en
// disco -- idempotente: si ya está guardado, no lo regenera (documento legal,
// no una vista previa). Separado de IFacturaReporteService (esa es la vista
// previa "Ver PDF", sin efectos secundarios, y debe seguir regenerando siempre).
public interface IFacturaArchivoService
{
    Task<AsegurarPdfResult> AsegurarPdfArchivadoAsync(int idFactura);
}
