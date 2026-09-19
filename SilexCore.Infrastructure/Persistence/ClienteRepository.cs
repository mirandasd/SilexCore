using Karin.Persistence.Dapper.Interfaces;
using SilexCore.Domain.Constants;
using SilexCore.Domain.Dtos;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;

namespace SilexCore.Infrastructure.Persistence;

public class ClienteRepository(ISqlExecutor sqlExecutor) : IClienteRepository
{
    #region private methods
    private Task<IEnumerable<T>> QueryAsync<T>(string spName, object? parameters = null)
        => sqlExecutor.QueryAsync<T>(spName, parameters, connectionName: ConnectionNames.Cliente);

    private Task<T?> QueryFirstOrDefaultAsync<T>(string spName, object? parameters = null)
        => sqlExecutor.QueryFirstOrDefaultAsync<T>(spName, parameters, connectionName: ConnectionNames.Cliente);

    private Task<(int RowsAffected, string OutputMessage)> ExecSpAsync(string spName, object? parameters = null)
        => sqlExecutor.ExecuteSpWithOutputAsync(spName, parameters, outputParamName: "msj", connectionName: ConnectionNames.Cliente);

    #endregion private methods

    public Task<(int RowsAffected, string Mensaje)> ActivarClienteAsync(int idCliente)
        => ExecSpAsync("ActivarCliente", new { IdCliente = idCliente });

    public Task<(int RowsAffected, string Mensaje)> ActualizarClienteAsync(UpdateClienteRequest cliente)
        => ExecSpAsync("ActualizarCliente", cliente);

    // Completa/actualiza régimen y actividades de un cliente existente con lo que dice Hacienda.
    // Todo en una transacción (nombres calificados con el esquema: dentro de la transacción el
    // parámetro connectionName se ignora, ver TransactionalSqlExecutor): agrega lo vigente con los
    // SP idempotentes de siempre y luego SincronizarDatosHaciendaCliente quita lo que ya no aplica.
    public Task ActualizarDatosHaciendaAsync(int idCliente, ActualizarDatosHaciendaRequest datos)
        => sqlExecutor.ExecuteInTransactionAsync(async tx =>
        {
            var cliente = await tx.QueryFirstOrDefaultAsync<ClienteResponse>("sw_cliente.ObtenerClientePorId", new { idCliente });
            if (cliente is null)
                throw new InvalidOperationException($"No existe el cliente #{idCliente}.");

            var regimenCodigo = 0;
            if (datos.Regimen is not null && datos.Regimen.Codigo > 0 && !string.IsNullOrWhiteSpace(datos.Regimen.Descripcion))
            {
                regimenCodigo = datos.Regimen.Codigo;
                await tx.ExecuteSpWithOutputAsync("sw_cliente.AgregarClienteRegimen", new
                {
                    idCliente,
                    descripcion = datos.Regimen.Descripcion!.Trim(),
                    codigo = datos.Regimen.Codigo
                });
            }

            var actividades = datos.Actividades
                .Where(a => !string.IsNullOrWhiteSpace(a.Codigo))
                .GroupBy(a => a.Codigo!.Trim())
                .Select(g => g.OrderByDescending(a => a.Estado).First())
                .ToList();

            foreach (var actividad in actividades)
            {
                await tx.ExecuteSpWithOutputAsync("sw_cliente.AgregarClienteActividad", new
                {
                    idCliente,
                    descripcion = (actividad.Descripcion ?? string.Empty).Trim(),
                    tipo = (actividad.Tipo ?? string.Empty).Trim(),
                    codigo = actividad.Codigo!.Trim()
                });
            }

            await tx.ExecuteSpWithOutputAsync("sw_cliente.SincronizarDatosHaciendaCliente", new
            {
                pIdCliente = idCliente,
                pRegimenCodigo = regimenCodigo,
                pCodigosActividades = string.Join(',', actividades.Select(a => a.Codigo!.Trim())),
                pCodigosActivas = string.Join(',', actividades.Where(a => a.Estado).Select(a => a.Codigo!.Trim()))
            });

            return true;
        });

    // Requiere Base de datos/sw_cliente_actualizaciones.sql aplicado (agrega OUT msj
    // a AgregarClienteRegimen/AgregarClienteActividad, que en producción no lo tenían).
    public Task<(int RowsAffected, string Mensaje)> AgregarClienteRegimenAsync(NewClienteRegimenRequest regimen)
        => ExecSpAsync("AgregarClienteRegimen", regimen);

    public Task<(int RowsAffected, string Mensaje)> AgregarClienteActividadAsync(NewClienteActividadRequest actividad)
        => ExecSpAsync("AgregarClienteActividad", actividad);

    public Task<(int RowsAffected, string Mensaje)> EliminarClienteAsync(int idCliente)
        => ExecSpAsync("EliminarCliente", new { IdCliente = idCliente });

    public async Task<ClienteResponse?> ObtenerClientePorIdAsync(int idCliente)
    {
        var cliente = await QueryFirstOrDefaultAsync<ClienteResponse>("ObtenerClientePorId", new { idCliente });
        if (cliente is null)
            return null;

        var regimenes = await QueryAsync<Regimen>("ObtenerClienteRegimen", new { idCliente });
        var actividades = await QueryAsync<Actividad>("ObtenerClienteActividades", new { idCliente });

        return cliente with
        {
            Regimen = regimenes.FirstOrDefault(),
            Actividades = actividades.ToList()
        };
    }

    public Task<IEnumerable<ClienteResponse>> ObtenerClientePorNombreOIdentificacionAsync(string busqueda)
        => QueryAsync<ClienteResponse>("ObtenerClientePorNombreOIdentificacion", new { dato = busqueda });

    // ObtenerClientes() no acepta parámetros en la BD actual (sin paginado todavía).
    // Trae RegimenCodigo/RegimenDescripcion inline (LEFT JOIN, no una consulta
    // aparte por cliente) -- antes la lista nunca traía régimen en absoluto,
    // así que el badge "Pendiente Hacienda" del frontend (que usa "¿tiene
    // régimen guardado?" como aproximación) salía siempre para todos, sin
    // importar el estado real del cliente.
    public async Task<IEnumerable<ClienteResponse>> ObtenerClientesAsync()
    {
        var filas = await QueryAsync<ClienteListRowDto>("ObtenerClientes");
        return filas.Select(f => new ClienteResponse
        {
            IdCliente = f.IdCliente,
            IdTipoIdentificacion = f.IdTipoIdentificacion,
            Identificacion = f.Identificacion,
            Nombre = f.Nombre,
            Correo = f.Correo,
            CodigoPais = f.CodigoPais,
            Telefono = f.Telefono,
            IdProvincia = f.IdProvincia,
            IdCanton = f.IdCanton,
            IdDistrito = f.IdDistrito,
            Direccion = f.Direccion,
            Estado = f.Estado,
            Regimen = f.RegimenCodigo is not null
                ? new Regimen { Codigo = f.RegimenCodigo.Value, Descripcion = f.RegimenDescripcion }
                : null
        });
    }

    private record ClienteListRowDto : ClienteResponse
    {
        public int? RegimenCodigo { get; init; }
        public string? RegimenDescripcion { get; init; }
    }

    public Task<int> ObtenerTotalClientesAsync()
        => QueryFirstOrDefaultAsync<int>("ObtenerTotalClientes");

    public async Task<AgregarClienteResponse> AgregarClienteAsync(NewClienteRequest cliente)
        => await QueryFirstOrDefaultAsync<AgregarClienteResponse>("AgregarCliente", cliente)
           ?? new AgregarClienteResponse { IdCliente = 0, Mensaje = "No se pudo agregar el cliente." };
}
