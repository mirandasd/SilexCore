using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Persistence;

public interface IOpcionVentaRepository
{
    Task<IEnumerable<CategoriaVentaResponse>> ObtenerCategoriasAsync();
    Task<IEnumerable<OpcionVentaResponse>> ObtenerOpcionesPorCategoriaAsync(int idCategoria);
    Task<AgregarOpcionVentaResponse> AgregarAsync(NewOpcionVentaRequest opcion);
    Task<(int RowsAffected, string Mensaje)> ActualizarAsync(UpdateOpcionVentaRequest opcion);
    Task<(int RowsAffected, string Mensaje)> ActivarAsync(int idOpcionVenta);
    Task<(int RowsAffected, string Mensaje)> DesactivarAsync(int idOpcionVenta);
}
