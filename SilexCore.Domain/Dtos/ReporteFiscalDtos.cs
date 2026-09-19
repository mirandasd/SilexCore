namespace SilexCore.Domain.Dtos;

// Fila de "reporte por tercero": D151 y el resumen de Recepción comparten
// exactamente esta forma (identificación/nombre del tercero + exento/gravado/
// exonerado/subtotal, agrupados por tipo de documento). Los SP devuelven los
// montos como DECIMAL crudo -- el formato para el PDF se aplica en el endpoint.
public record ReporteFiscalPorTerceroItem
{
    public string? Ident { get; init; }
    public string? Tipo { get; init; }
    public string? Identificacion { get; init; }
    public string? Nombre { get; init; }
    public decimal Exento { get; init; }
    public decimal Gravado { get; init; }
    public decimal Exonerado { get; init; }
    public decimal Subtotal { get; init; }
}

// Detalle de D151 por cliente: mismo desglose exento/gravado/exonerado, pero por
// documento individual (fecha + consecutivo) en vez de agrupado por tercero.
public record ReporteD151ClienteItem
{
    public string? Ident { get; init; }
    public string? Tipo { get; init; }
    public string? Fecha { get; init; }
    public string? Consecutivo { get; init; }
    public decimal Exento { get; init; }
    public decimal Gravado { get; init; }
    public decimal Exonerado { get; init; }
    public decimal Subtotal { get; init; }
}

// ReporteVentas sí devuelve texto ya formateado (FORMAT() en el SP).
public record ReporteVentasItem
{
    public string? Producto { get; init; }
    public string? Cantidad { get; init; }
    public string? Valor { get; init; }
}
