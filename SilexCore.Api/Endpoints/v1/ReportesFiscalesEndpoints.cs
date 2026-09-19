using System.Globalization;
using SilexCore.Api.Interfaces;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;

namespace SilexCore.Api.Endpoints.v1;

// Reportes fiscales/gerenciales heredados del sistema PHP anterior (ver
// AntiguoSistemaReportes/): desglose exento/gravado/exonerado de Factura+Nota+
// Recepción por negocio (D151), el mismo desglose por cliente (D151Cliente), el
// resumen de solo Recepción, y ventas de materiales por producto.
//
// `formato`: "pdf" (default) o "html" renderizan la plantilla vía ReportingService;
// "json" devuelve los mismos datos como filas numéricas, para mostrarlos en la
// tabla de silex-app y exportarlos a Excel.
public class ReportesFiscalesEndpoints : IEndpointModule
{
    public void RegistrarEndpoints(IEndpointRouteBuilder app)
    {
        var grupo = app.MapGroup("/api/reportes")
                       .WithTags("ReportesFiscales")
                       .RequireAuthorization();

        grupo.MapGet("/d151/negocio/{idEntidad:int}", async (int idEntidad, DateTime fechaInicio, DateTime fechaFin, string? formato, IReporteFiscalRepository repo, IUsuarioRepository usuarioRepo, IReporteService reportes, IImagenReporteService imagenes) =>
        {
            if (fechaFin < fechaInicio) return RangoInvalido();

            var filas = (await repo.ObtenerReporteD151Async(fechaInicio, fechaFin, idEntidad)).ToList();
            var totales = filas.Select(f => (f.Tipo, f.Exento, f.Gravado, f.Exonerado, f.Subtotal)).ToList();

            if (EsJson(formato))
            {
                return Results.Ok(new
                {
                    filas = filas.Select(f => new { tipo = f.Tipo, identificacion = f.Identificacion, nombre = f.Nombre, exento = f.Exento, gravado = f.Gravado, exonerado = f.Exonerado, subtotal = f.Subtotal }),
                    totalesPorTipo = TotalesPorTipoNumericos(totales)
                });
            }

            var entidad = await usuarioRepo.ObtenerEntidadReporteAsync(idEntidad);

            var datos = new
            {
                negocio = entidad?.RazonSocial ?? $"Negocio #{idEntidad}",
                fecha_inicio = fechaInicio.ToString("dd/MM/yyyy"),
                fecha_fin = fechaFin.ToString("dd/MM/yyyy"),
                generado_en = DateTime.Now.ToString("dd/MM/yyyy HH:mm"),
                logo_data_uri = await imagenes.ObtenerComoDataUriAsync(entidad?.LogoArchivo),
                fondo_data_uri = await imagenes.ObtenerComoDataUriAsync(entidad?.FondoArchivo),
                filas = filas.Select(f => new { tipo = f.Tipo, identificacion = f.Identificacion, nombre = f.Nombre, exento = Monto(f.Exento), gravado = Monto(f.Gravado), exonerado = Monto(f.Exonerado), subtotal = Monto(f.Subtotal) }),
                totales_por_tipo = TotalesPorTipo(totales)
            };

            var (contenido, contentType) = await reportes.GenerarReporteAsync("ReporteD151", datos, formato ?? "pdf");
            return Results.File(contenido, contentType, contentType == "application/pdf" ? "reporte-d151.pdf" : null);
        })
        .WithName("GenerarReporteD151");

        grupo.MapGet("/d151-cliente/negocio/{idEntidad:int}/cliente/{idCliente:int}", async (int idEntidad, int idCliente, DateTime fechaInicio, DateTime fechaFin, string? formato, IReporteFiscalRepository repo, IUsuarioRepository usuarioRepo, IClienteRepository clienteRepo, IReporteService reportes, IImagenReporteService imagenes) =>
        {
            if (fechaFin < fechaInicio) return RangoInvalido();

            var filas = (await repo.ObtenerReporteD151PorClienteAsync(fechaInicio, fechaFin, idEntidad, idCliente)).ToList();
            var totales = filas.Select(f => (f.Tipo, f.Exento, f.Gravado, f.Exonerado, f.Subtotal)).ToList();

            if (EsJson(formato))
            {
                return Results.Ok(new
                {
                    filas = filas.Select(f => new { fecha = f.Fecha, tipo = f.Tipo, consecutivo = f.Consecutivo, exento = f.Exento, gravado = f.Gravado, exonerado = f.Exonerado, subtotal = f.Subtotal }),
                    totalesPorTipo = TotalesPorTipoNumericos(totales)
                });
            }

            var entidad = await usuarioRepo.ObtenerEntidadReporteAsync(idEntidad);
            var cliente = await clienteRepo.ObtenerClientePorIdAsync(idCliente);

            var datos = new
            {
                negocio = entidad?.RazonSocial ?? $"Negocio #{idEntidad}",
                cliente = cliente?.Nombre ?? $"Cliente #{idCliente}",
                fecha_inicio = fechaInicio.ToString("dd/MM/yyyy"),
                fecha_fin = fechaFin.ToString("dd/MM/yyyy"),
                generado_en = DateTime.Now.ToString("dd/MM/yyyy HH:mm"),
                logo_data_uri = await imagenes.ObtenerComoDataUriAsync(entidad?.LogoArchivo),
                fondo_data_uri = await imagenes.ObtenerComoDataUriAsync(entidad?.FondoArchivo),
                filas = filas.Select(f => new { fecha = f.Fecha, tipo = f.Tipo, consecutivo = f.Consecutivo, exento = Monto(f.Exento), gravado = Monto(f.Gravado), exonerado = Monto(f.Exonerado), subtotal = Monto(f.Subtotal) }),
                totales_por_tipo = TotalesPorTipo(totales)
            };

            var (contenido, contentType) = await reportes.GenerarReporteAsync("ReporteD151Cliente", datos, formato ?? "pdf");
            return Results.File(contenido, contentType, contentType == "application/pdf" ? "reporte-d151-cliente.pdf" : null);
        })
        .WithName("GenerarReporteD151Cliente");

        grupo.MapGet("/recepcion-resumen/negocio/{idEntidad:int}", async (int idEntidad, DateTime fechaInicio, DateTime fechaFin, string? formato, IReporteFiscalRepository repo, IUsuarioRepository usuarioRepo, IReporteService reportes, IImagenReporteService imagenes) =>
        {
            if (fechaFin < fechaInicio) return RangoInvalido();

            var filas = (await repo.ObtenerReporteRecepcionResumenAsync(fechaInicio, fechaFin, idEntidad)).ToList();
            var totales = filas.Select(f => (f.Tipo, f.Exento, f.Gravado, f.Exonerado, f.Subtotal)).ToList();

            if (EsJson(formato))
            {
                return Results.Ok(new
                {
                    filas = filas.Select(f => new { tipo = f.Tipo, identificacion = f.Identificacion, nombre = f.Nombre, exento = f.Exento, gravado = f.Gravado, exonerado = f.Exonerado, subtotal = f.Subtotal }),
                    totalesPorTipo = TotalesPorTipoNumericos(totales)
                });
            }

            var entidad = await usuarioRepo.ObtenerEntidadReporteAsync(idEntidad);

            var datos = new
            {
                negocio = entidad?.RazonSocial ?? $"Negocio #{idEntidad}",
                fecha_inicio = fechaInicio.ToString("dd/MM/yyyy"),
                fecha_fin = fechaFin.ToString("dd/MM/yyyy"),
                generado_en = DateTime.Now.ToString("dd/MM/yyyy HH:mm"),
                logo_data_uri = await imagenes.ObtenerComoDataUriAsync(entidad?.LogoArchivo),
                fondo_data_uri = await imagenes.ObtenerComoDataUriAsync(entidad?.FondoArchivo),
                filas = filas.Select(f => new { tipo = f.Tipo, identificacion = f.Identificacion, nombre = f.Nombre, exento = Monto(f.Exento), gravado = Monto(f.Gravado), exonerado = Monto(f.Exonerado), subtotal = Monto(f.Subtotal) }),
                totales_por_tipo = TotalesPorTipo(totales)
            };

            var (contenido, contentType) = await reportes.GenerarReporteAsync("ReporteRecepcionResumen", datos, formato ?? "pdf");
            return Results.File(contenido, contentType, contentType == "application/pdf" ? "reporte-recepcion.pdf" : null);
        })
        .WithName("GenerarReporteRecepcionResumen");

        grupo.MapGet("/ventas/negocio/{idEntidad:int}", async (int idEntidad, DateTime fechaInicio, DateTime fechaFin, string? formato, IReporteFiscalRepository repo, IUsuarioRepository usuarioRepo, IReporteService reportes, IImagenReporteService imagenes) =>
        {
            if (fechaFin < fechaInicio) return RangoInvalido();

            var filas = (await repo.ObtenerReporteVentasAsync(fechaInicio, fechaFin, idEntidad)).ToList();

            // El SP de ventas devuelve cantidad y valor ya formateados como texto (FORMAT()).
            if (EsJson(formato))
                return Results.Ok(new { filas = filas.Select(f => new { producto = f.Producto, cantidad = ParseMonto(f.Cantidad), valor = ParseMonto(f.Valor) }) });

            var entidad = await usuarioRepo.ObtenerEntidadReporteAsync(idEntidad);

            var datos = new
            {
                negocio = entidad?.RazonSocial ?? $"Negocio #{idEntidad}",
                fecha_inicio = fechaInicio.ToString("dd/MM/yyyy"),
                fecha_fin = fechaFin.ToString("dd/MM/yyyy"),
                generado_en = DateTime.Now.ToString("dd/MM/yyyy HH:mm"),
                logo_data_uri = await imagenes.ObtenerComoDataUriAsync(entidad?.LogoArchivo),
                fondo_data_uri = await imagenes.ObtenerComoDataUriAsync(entidad?.FondoArchivo),
                filas = filas.Select(f => new { producto = f.Producto, cantidad = f.Cantidad, valor = f.Valor })
            };

            var (contenido, contentType) = await reportes.GenerarReporteAsync("ReporteVentas", datos, formato ?? "pdf");
            return Results.File(contenido, contentType, contentType == "application/pdf" ? "reporte-ventas.pdf" : null);
        })
        .WithName("GenerarReporteVentas");
    }

    private static bool EsJson(string? formato) => string.Equals(formato, "json", StringComparison.OrdinalIgnoreCase);

    private static IResult RangoInvalido()
        => Results.BadRequest(new { mensaje = "La fecha final no puede ser anterior a la fecha inicial." });

    // Mismo "TOTAL ANUAL" que el reporte D151/Recepción del sistema PHP anterior
    // mostraba al final (una fila por tipo de documento: Factura, N. Crédito,
    // Recepción - Fact, etc.).
    private static List<(string Tipo, decimal Exento, decimal Gravado, decimal Exonerado, decimal Subtotal)> SumarPorTipo(
        IEnumerable<(string? Tipo, decimal Exento, decimal Gravado, decimal Exonerado, decimal Subtotal)> filas)
        => filas
            .GroupBy(f => f.Tipo ?? string.Empty)
            .Select(g => (g.Key, g.Sum(f => f.Exento), g.Sum(f => f.Gravado), g.Sum(f => f.Exonerado), g.Sum(f => f.Subtotal)))
            .ToList();

    private static IEnumerable<object> TotalesPorTipo(IEnumerable<(string? Tipo, decimal Exento, decimal Gravado, decimal Exonerado, decimal Subtotal)> filas)
        => SumarPorTipo(filas).Select(t => new
        {
            tipo = t.Tipo,
            exento = Monto(t.Exento),
            gravado = Monto(t.Gravado),
            exonerado = Monto(t.Exonerado),
            subtotal = Monto(t.Subtotal)
        });

    private static IEnumerable<object> TotalesPorTipoNumericos(IEnumerable<(string? Tipo, decimal Exento, decimal Gravado, decimal Exonerado, decimal Subtotal)> filas)
        => SumarPorTipo(filas).Select(t => new
        {
            tipo = t.Tipo,
            exento = t.Exento,
            gravado = t.Gravado,
            exonerado = t.Exonerado,
            subtotal = t.Subtotal
        });

    // Único punto de formato de montos de estos reportes (miles con coma, dos
    // decimales) -- antes las filas salían crudas ("6798500.00") y solo los
    // totales llevaban separador de miles.
    private static string Monto(decimal valor) => valor.ToString("N2", CultureInfo.InvariantCulture);

    // FORMAT() de MariaDB devuelve "1,234.50" (miles con coma, punto decimal).
    private static decimal ParseMonto(string? valor)
        => decimal.TryParse(valor, NumberStyles.Number, CultureInfo.InvariantCulture, out var resultado) ? resultado : 0m;
}
