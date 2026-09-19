using Karin.Persistence.Dapper.Interfaces;
using SilexCore.Domain.Constants;
using SilexCore.Domain.Dtos;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;

namespace SilexCore.Infrastructure.Persistence;

public class ReporteFiscalRepository(ISqlExecutor sqlExecutor) : IReporteFiscalRepository
{
    public Task<IEnumerable<ReporteFiscalPorTerceroItem>> ObtenerReporteD151Async(DateTime fechaInicio, DateTime fechaFin, int idEntidad)
        => sqlExecutor.QueryAsync<ReporteFiscalPorTerceroItem>("Reporte_D151", new
        {
            fecha_inicio = fechaInicio.ToString("yyyy-MM-dd"),
            fecha_final = fechaFin.ToString("yyyy-MM-dd"),
            id_entidad = idEntidad
        }, connectionName: ConnectionNames.Default);

    public Task<IEnumerable<ReporteD151ClienteItem>> ObtenerReporteD151PorClienteAsync(DateTime fechaInicio, DateTime fechaFin, int idEntidad, int idCliente)
        => sqlExecutor.QueryAsync<ReporteD151ClienteItem>("Reporte_D151Cliente", new
        {
            fecha_inicio = fechaInicio.ToString("yyyy-MM-dd"),
            fecha_final = fechaFin.ToString("yyyy-MM-dd"),
            id_entidad = idEntidad,
            id_cliente = idCliente
        }, connectionName: ConnectionNames.Default);

    public Task<IEnumerable<ReporteFiscalPorTerceroItem>> ObtenerReporteRecepcionResumenAsync(DateTime fechaInicio, DateTime fechaFin, int idEntidad)
        => sqlExecutor.QueryAsync<ReporteFiscalPorTerceroItem>("Reporte_Recepcion", new
        {
            fecha_inicio = fechaInicio.ToString("yyyy-MM-dd"),
            fecha_final = fechaFin.ToString("yyyy-MM-dd"),
            id_entidad = idEntidad
        }, connectionName: ConnectionNames.Default);

    // ReporteVentas usa nombres de parámetro distintos (fecha1/fecha2/idEntidad) --
    // así están declarados en el SP real de producción, no es un typo.
    public Task<IEnumerable<ReporteVentasItem>> ObtenerReporteVentasAsync(DateTime fechaInicio, DateTime fechaFin, int idEntidad)
        => sqlExecutor.QueryAsync<ReporteVentasItem>("ReporteVentas", new
        {
            fecha1 = fechaInicio.ToString("yyyy-MM-dd"),
            fecha2 = fechaFin.ToString("yyyy-MM-dd"),
            idEntidad
        }, connectionName: ConnectionNames.Default);
}
