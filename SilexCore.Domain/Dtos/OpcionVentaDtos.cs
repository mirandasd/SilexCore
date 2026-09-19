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
    // Referencia al catálogo real de Hacienda (sw_hacienda.unidadmedida) -- NULL
    // en productos que existían antes de este catálogo quedar wireado acá.
    public int? IdUnidadMedida { get; init; }
    public int Categoria { get; init; }
    public string? Opcion { get; init; }
    public string? CodigoCabys { get; init; }
    public string? DetalleCabys { get; init; }
    public bool Estado { get; init; }
}

// tbl_opcion_venta.tipo siempre vale "04" en los datos reales (no se le conoce
// otro uso ni el frontend lo muestra) -- se manda fijo desde el repositorio,
// no se expone como campo editable en el formulario de alta.
//
// UnidadMedida (texto) se sigue mandando -- es la columna heredada corta,
// todavía NOT NULL -- resuelta en el frontend desde el catálogo real
// (ObtenerUnidadesMedidaAsync().Codigo) a partir de IdUnidadMedida.
//
// Sin Codigo a propósito: antes lo escribía la persona (riesgo real de
// duplicados, el SP solo lo detectaba al intentar guardar) -- ahora
// AgregarOpcionDeVenta lo calcula él mismo (MAX(codigo)+1 con bloqueo) y lo
// devuelve en AgregarOpcionVentaResponse.
public record NewOpcionVentaRequest
{
    public string Opcion { get; init; } = string.Empty;
    public string UnidadMedida { get; init; } = string.Empty;
    public int IdUnidadMedida { get; init; }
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
    public int IdUnidadMedida { get; init; }
    public int Categoria { get; init; }
    public string? CodigoCabys { get; init; }
    public string? DetalleCabys { get; init; }
}

public record AgregarOpcionVentaResponse
{
    public int IdOpcionVenta { get; init; }
    public string? Codigo { get; init; }
    public string? Mensaje { get; init; }
}
