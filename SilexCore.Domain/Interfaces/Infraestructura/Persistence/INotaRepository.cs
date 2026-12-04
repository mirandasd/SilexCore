using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Persistence;

public interface INotaRepository
{
    Task<RegistrarNotaCreditoResult> RegistrarNotaCreditoAsync(RegistrarNotaCreditoRequest nota);
    Task<IEnumerable<DocumentosPorNegocioResponse>> ObtenerNotasPorNegocioAsync(int idEntidad);

    // Consulta histórica sin el límite de 100 filas de ObtenerNotasPorNegocioAsync --
    // para encontrar documentos viejos que ya salieron de la ventana reciente.
    Task<IEnumerable<DocumentosPorNegocioResponse>> ObtenerNotasPorNegocioYMesAsync(int idEntidad, int anio, int mes);
    Task<NotaResponse?> ObtenerNotaPorIdAsync(int idNota);

    Task<(int RowsAffected, string Mensaje)> GuardarHistoricoNotaAsync(
        int idNota, string clave, string pathXml, string pathPdf, string pathRespuesta, int estadoEnvio, int estadoHacienda);

    Task<HistoricoNotaDto?> ObtenerHistoricoNotaPorIdAsync(int idNota);

    // Updates puntuales sobre la fila de histórico activa -- separados de
    // GuardarHistoricoNotaAsync/SP_AgregarHistoricoNota a propósito: el PDF y la
    // notificación ocurren en pasos posteriores al envío a Hacienda, y no deben
    // re-disparar la lógica de código de seguridad de ese SP.
    Task<(int RowsAffected, string Mensaje)> ActualizarPdfHistoricoNotaAsync(int idNota, string pathPdf);
    Task<(int RowsAffected, string Mensaje)> ActualizarEstadoHaciendaHistoricoNotaAsync(int idNota, int estadoHacienda, string pathRespuesta);
    Task<(int RowsAffected, string Mensaje)> MarcarNotificacionNotaAsync(int idNota, string destinatario);
}
