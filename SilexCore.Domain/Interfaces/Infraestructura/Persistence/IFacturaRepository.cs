using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Persistence;

public interface IFacturaRepository
{
    Task<(int RowsAffected, string Mensaje)> AgregarDetalleFacturaAsync(AgregarDetalleFacturaRequest detalleFactura);
    Task<(int RowsAffected, string Mensaje)> AgregarExoneracionAsync(ExoneracionRequest exoneracion);
    Task<(int RowsAffected, string Mensaje)> AgregarFacturaAsync(AgregarFacturaRequest factura);
    Task<RegistrarFacturaResult> RegistrarFacturaCompletaAsync(RegistrarFacturaRequest request);

    // Persiste el resultado del envío a Hacienda (Clave/rutas/estado) en
    // facturacionfacturahst. SP_AgregarHistoricoFactura desactiva cualquier
    // historico previo (Estado=0) e inserta uno nuevo -- así que también sirve
    // para reintentos/reenvíos, no solo el primer envío.
    Task<(int RowsAffected, string Mensaje)> GuardarHistoricoFacturaAsync(
        int idFactura, string clave, string pathXml, string pathPdf, string pathRespuesta, int estadoEnvio, int estadoHacienda);
    Task<IEnumerable<ExoneracionResponse>> ObtenerExoneracionPorIdClienteAsync(int idCliente);
    Task<IEnumerable<ExoneracionCabysItem>> ObtenerExoneracionCabysPorIdAsync(int idExoneracion);
    Task<IEnumerable<FacturaPorConsecutivoResponse>> ObtenerFacturaPorConsecutivoYNegocioAsync(int idEntidad, string consecutivo);
    Task<IEnumerable<FacturaReferenciaResponse>> BuscarFacturaParaNotaAsync(int idEntidad, string consecutivo);
    Task<FacturaResponse?> ObtenerFacturaPorIdAsync(int idFactura);
    Task<IEnumerable<DetalleFacturaResponse>> ObtenerDetalleFacturaPorIdAsync(int idFactura);

    // Para el reporte/listado de NOTAS, no de la factura en vivo: una nota que
    // "Anula documento de referencia" pone en 0 el estado de las líneas de la
    // factura original (para el balance de apilado), así que la consulta de
    // arriba (filtra estado=1) deja a la nota sin su propio detalle que
    // mostrar -- el mismo problema que el XML ya no tiene porque
    // SP_ObtenerDetalleServicioXml nunca filtró por estado. Esta consulta
    // espeja esa misma lógica para que el PDF/monto de la nota coincida con
    // lo que realmente se le envió a Hacienda.
    Task<IEnumerable<DetalleFacturaResponse>> ObtenerDetalleFacturaParaNotaPorIdAsync(int idFactura);
    Task<IEnumerable<DocumentosPorNegocioResponse>> ObtenerFacturasPorNegocioAsync(int idEntidad);

    // Consulta histórica sin el límite de 100 filas de ObtenerFacturasPorNegocioAsync --
    // para encontrar documentos viejos que ya salieron de la ventana reciente.
    Task<IEnumerable<DocumentosPorNegocioResponse>> ObtenerFacturasPorNegocioYMesAsync(int idEntidad, int anio, int mes);
    Task<HistoricoFacturaDto?> ObtenerHistoricoFacturaPorIdAsync(int idFactura);

    // Updates puntuales sobre la fila de histórico activa -- separados de
    // GuardarHistoricoFacturaAsync/SP_AgregarHistoricoFactura a propósito: el PDF
    // y la notificación ocurren en pasos posteriores al envío a Hacienda, y no
    // deben re-disparar la lógica de Clave/código de seguridad de ese SP.
    Task<(int RowsAffected, string Mensaje)> ActualizarPdfHistoricoFacturaAsync(int idFactura, string pathPdf);
    Task<(int RowsAffected, string Mensaje)> ActualizarEstadoHaciendaHistoricoFacturaAsync(int idFactura, int estadoHacienda, string pathRespuesta);
    Task<(int RowsAffected, string Mensaje)> MarcarNotificacionFacturaAsync(int idFactura, string destinatario);
}
