using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Services;

// Mismo propósito que IFacturaArchivoService: asegura que el PDF de una nota ya
// aceptada por Hacienda exista en disco, sin regenerarlo si ya está guardado.
public interface INotaArchivoService
{
    Task<AsegurarPdfResult> AsegurarPdfArchivadoAsync(int idNota);
}
