namespace SilexCore.Domain.Dtos;

public record CategoriaVentaResponse
{
    public int IdCategoria { get; init; }
    public string? CodCategoria { get; init; }
    public string? Descripcion { get; init; }
    public bool Estado { get; init; }
}

public record OpcionVentaResponse
{
    public int IdOpcionVenta { get; init; }
    public string? Codigo { get; init; }
    public string? Tipo { get; init; }
    public string? UnidadMedida { get; init; }
    public int Categoria { get; init; }
    public string? Opcion { get; init; }
    public string? CodigoCabys { get; init; }
    public string? DetalleCabys { get; init; }
    public bool Estado { get; init; }
}

// tbl_opcion_venta.tipo siempre vale "04" en los datos reales (no se le conoce
// otro uso ni el frontend lo muestra) -- se manda fijo desde el repositorio,
// no se expone como campo editable en el formulario de alta.
public record NewOpcionVentaRequest
{
    public string Codigo { get; init; } = string.Empty;
    public string Opcion { get; init; } = string.Empty;
    public string UnidadMedida { get; init; } = string.Empty;
    public int Categoria { get; init; }
    public string? CodigoCabys { get; init; }
    public string? DetalleCabys { get; init; }
}

public record UpdateOpcionVentaRequest
{
    public int IdOpcionVenta { get; init; }
    public string Codigo { get; init; } = string.Empty;
    public string Opcion { get; init; } = string.Empty;
    public string UnidadMedida { get; init; } = string.Empty;
    public int Categoria { get; init; }
    public string? CodigoCabys { get; init; }
    public string? DetalleCabys { get; init; }
}

public record AgregarOpcionVentaResponse
{
    public int IdOpcionVenta { get; init; }
    public string? Mensaje { get; init; }
}
