using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Services;

// Mismo propósito que IFacturaArchivoService: asegura que el PDF de una
// recepción ya confirmada por Hacienda exista en disco, sin regenerarlo si ya
// está guardado.
public interface IRecepcionArchivoService
{
    Task<AsegurarPdfResult> AsegurarPdfArchivadoAsync(int idRecepcionDocumento);
}
