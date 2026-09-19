using Karin.Persistence.Dapper.Interfaces;
using SilexCore.Domain.Constants;
using SilexCore.Domain.Dtos;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;

namespace SilexCore.Infrastructure.Persistence;

public class OpcionVentaRepository(ISqlExecutor sqlExecutor) : IOpcionVentaRepository
{
    public Task<IEnumerable<CategoriaVentaResponse>> ObtenerCategoriasAsync()
        => sqlExecutor.QueryAsync<CategoriaVentaResponse>("ObtenerCategoriasDeVenta", connectionName: ConnectionNames.Administracion);

    public Task<IEnumerable<OpcionVentaResponse>> ObtenerOpcionesPorCategoriaAsync(int idCategoria)
        => sqlExecutor.QueryAsync<OpcionVentaResponse>("ObtenerOpcionesDeVentaPorCategoria", new { IdCategoria = idCategoria }, connectionName: ConnectionNames.Administracion);

    // AgregarOpcionDeVenta no admite CABYS al crear -- si viene en la request,
    // se asigna aparte con ActualizarCabysEnOpcionDeVenta (mismo SP que usa la
    // edición), todo dentro de una sola transacción.
    public Task<AgregarOpcionVentaResponse> AgregarAsync(NewOpcionVentaRequest opcion)
        => sqlExecutor.ExecuteInTransactionAsync(async tx =>
        {
            // El código ya no lo manda el cliente -- AgregarOpcionDeVenta lo calcula
            // y lo devuelve (MAX(codigo)+1 con FOR UPDATE, mismo criterio que el
            // consecutivo de facturas) para que nadie tenga que adivinar/escribir
            // uno que podría ya existir.
            var creado = await tx.QueryFirstOrDefaultAsync<AgregarOpcionVentaResponse>("AgregarOpcionDeVenta", new
            {
                tipo = "04", // único valor que existe hoy en tbl_opcion_venta.tipo
                opcion.Opcion,
                opcion.UnidadMedida,
                opcion.IdUnidadMedida,
                opcion.Categoria
            });

            if (creado is null || creado.IdOpcionVenta <= 0)
                throw new InvalidOperationException(creado?.Mensaje ?? "No se pudo agregar el producto.");

            if (!string.IsNullOrWhiteSpace(opcion.CodigoCabys))
            {
                await tx.ExecuteSpWithOutputAsync("ActualizarCabysEnOpcionDeVenta", new
                {
                    IdOpcionVenta = creado.IdOpcionVenta,
                    opcion.CodigoCabys,
                    opcion.DetalleCabys
                });
            }

            return creado;
        }, connectionName: ConnectionNames.Administracion);

    public Task<(int RowsAffected, string Mensaje)> ActualizarAsync(UpdateOpcionVentaRequest opcion)
        => sqlExecutor.ExecuteInTransactionAsync(async tx =>
        {
            var (rows, mensaje) = await tx.ExecuteSpWithOutputAsync("ActualizarOpcionDeVenta", new
            {
                opcion.IdOpcionVenta,
                opcion.Codigo,
                tipo = "04",
                opcion.Opcion,
                opcion.UnidadMedida,
                opcion.IdUnidadMedida,
                opcion.Categoria
            });

            if (rows <= 0)
                return (rows, mensaje);

            await tx.ExecuteSpWithOutputAsync("ActualizarCabysEnOpcionDeVenta", new
            {
                opcion.IdOpcionVenta,
                opcion.CodigoCabys,
                opcion.DetalleCabys
            });

            return (rows, mensaje);
        }, connectionName: ConnectionNames.Administracion);

    public Task<(int RowsAffected, string Mensaje)> ActivarAsync(int idOpcionVenta)
        => sqlExecutor.ExecuteSpWithOutputAsync("ActivarOpcionDeVenta", new { idOpcionVenta }, connectionName: ConnectionNames.Administracion);

    public Task<(int RowsAffected, string Mensaje)> DesactivarAsync(int idOpcionVenta)
        => sqlExecutor.ExecuteSpWithOutputAsync("EliminarOpcionDeVenta", new { idOpcionVenta }, connectionName: ConnectionNames.Administracion);
}
