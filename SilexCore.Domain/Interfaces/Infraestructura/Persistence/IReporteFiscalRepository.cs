using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Persistence;

// Reportes que resumen Factura/Nota/Recepción por negocio, heredados del sistema
// PHP anterior (ver AntiguoSistemaReportes/) -- las SP viven en producción desde
// 2026-08-03 (ver Base de datos/2026-09-17_reportes_fiscales.sql, que las
// versiona por primera vez sin cambiarles la lógica). La exoneración se trata
// binaria (una línea exonerada = 100% exonerada), igual que hoy en producción --
// no el prorrateo por porcentaje real que ya usa Factura, a propósito, para no
// cambiar de método de cálculo en medio de un período fiscal ya reportado a Hacienda.
public interface IReporteFiscalRepository
{
    Task<IEnumerable<ReporteFiscalPorTerceroItem>> ObtenerReporteD151Async(DateTime fechaInicio, DateTime fechaFin, int idEntidad);
    Task<IEnumerable<ReporteD151ClienteItem>> ObtenerReporteD151PorClienteAsync(DateTime fechaInicio, DateTime fechaFin, int idEntidad, int idCliente);
    Task<IEnumerable<ReporteFiscalPorTerceroItem>> ObtenerReporteRecepcionResumenAsync(DateTime fechaInicio, DateTime fechaFin, int idEntidad);
    Task<IEnumerable<ReporteVentasItem>> ObtenerReporteVentasAsync(DateTime fechaInicio, DateTime fechaFin, int idEntidad);
}
