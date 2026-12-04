using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Persistence;

public interface IRecepcionRepository
{
    Task<(int RowsAffected, string Mensaje)> AgregarRecepcionAsync(RecepcionRequest recepcion);
    Task<IEnumerable<DocumentosPorNegocioResponse>> ObtenerRecepcionesPorNegocioAsync(int idEntidad);

    // Consulta histórica sin el límite de 100 filas de ObtenerRecepcionesPorNegocioAsync --
    // para encontrar documentos viejos que ya salieron de la ventana reciente.
    Task<IEnumerable<DocumentosPorNegocioResponse>> ObtenerRecepcionesPorNegocioYMesAsync(int idEntidad, int anio, int mes);
    Task<RecepcionDetalleResponse?> ObtenerPorIdAsync(int idRecepcionDocumento);
    // ValidarClaveRecepcionDeDocumento es un SELECT plano (sin OUT msj): devuelve
    // el Id de la recepción si la clave ya fue recibida, o null si no existe.
    Task<int?> ValidarClaveRecepcionDeDocumentoAsync(string clave);

    Task<(int RowsAffected, string Mensaje)> GuardarHistoricoRecepcionAsync(
        int idRecepcion, string consecutivo, string pathXml, string pathPdf, string pathRespuesta, int estadoEnvio, int estadoHacienda);

    Task<HistoricoRecepcionDto?> ObtenerHistoricoRecepcionPorIdAsync(int idRecepcionDocumento);

    // Updates puntuales sobre la fila de histórico activa -- mismo criterio que
    // IFacturaRepository/INotaRepository (el PDF y la notificación ocurren
    // después de la respuesta de Hacienda).
    Task<(int RowsAffected, string Mensaje)> ActualizarPdfHistoricoRecepcionAsync(int idRecepcionDocumento, string pathPdf);
    Task<(int RowsAffected, string Mensaje)> ActualizarEstadoHaciendaHistoricoRecepcionAsync(int idRecepcionDocumento, int estadoHacienda, string pathRespuesta);
    Task<(int RowsAffected, string Mensaje)> MarcarNotificacionRecepcionAsync(int idRecepcionDocumento, string destinatario);
}
