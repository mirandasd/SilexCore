using SilexCore.Api.Filters;
using MySql.Data.MySqlClient;
using SilexCore.Api.Interfaces;
using SilexCore.Domain.Dtos;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;

namespace SilexCore.Api.Endpoints.v1;

// Alta/edición del catálogo de productos y servicios (tbl_opcion_venta) que el
// cliente ha ido definiendo por años -- solo Admin, porque afecta el CABYS y
// la tarifa que se usan para facturar (impacto fiscal, no es algo operativo
// del día a día como registrar una factura). La consulta de solo lectura vive
// en CatalogoEndpoints (esa sí la usa cualquier usuario autenticado).
public class ProductoEndpoints : IEndpointModule
{
    public void RegistrarEndpoints(IEndpointRouteBuilder app)
    {
        var grupo = app.MapGroup("/api/productos")
                       .WithTags("Productos")
                       .RequireAuthorization("RequiereRolAdmin");

        grupo.MapPost("/", async (NewOpcionVentaRequest producto, IOpcionVentaRepository repo) =>
        {
            try
            {
                var resultado = await repo.AgregarAsync(producto);
                return Results.Created($"/api/productos/{resultado.IdOpcionVenta}", resultado);
            }
            // AgregarOpcionDeVenta valida código/opción duplicados con SIGNAL
            // SQLSTATE -- llega acá como MySqlException, no como resultado normal.
            catch (MySqlException ex) when (ex.Number == 1644)
            {
                return Results.BadRequest(new { mensaje = ex.Message });
            }
            catch (InvalidOperationException ex)
            {
                return Results.BadRequest(new { mensaje = ex.Message });
            }
        })
        .Validar<NewOpcionVentaRequest>()
        .WithName("AgregarProducto");

        grupo.MapPut("/", async (UpdateOpcionVentaRequest producto, IOpcionVentaRepository repo) =>
        {
            try
            {
                var (rows, mensaje) = await repo.ActualizarAsync(producto);
                return rows > 0 ? Results.Ok(new { mensaje }) : Results.BadRequest(new { mensaje });
            }
            catch (MySqlException ex) when (ex.Number == 1644)
            {
                return Results.BadRequest(new { mensaje = ex.Message });
            }
        })
        .Validar<UpdateOpcionVentaRequest>()
        .WithName("ActualizarProducto");

        grupo.MapPatch("/{idOpcionVenta:int}/activar", async (int idOpcionVenta, IOpcionVentaRepository repo) =>
        {
            var (rows, mensaje) = await repo.ActivarAsync(idOpcionVenta);
            return rows > 0 ? Results.Ok(new { mensaje }) : Results.BadRequest(new { mensaje });
        })
        .WithName("ActivarProducto");

        grupo.MapDelete("/{idOpcionVenta:int}", async (int idOpcionVenta, IOpcionVentaRepository repo) =>
        {
            var (rows, mensaje) = await repo.DesactivarAsync(idOpcionVenta);
            return rows > 0 ? Results.Ok(new { mensaje }) : Results.BadRequest(new { mensaje });
        })
        .WithName("DesactivarProducto");
    }
}
