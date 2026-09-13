using System.Data;
using Karin.Persistence.Dapper.Interfaces;
using Moq;
using SilexCore.Domain.Dtos;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Infrastructure.Persistence;
using SilexCore.Tests.TestHelpers;

namespace SilexCore.Tests;

public class OpcionVentaRepositoryTests
{
    private readonly Mock<ISqlExecutor> _sqlExecutor = new();
    private readonly IOpcionVentaRepository _repo;

    public OpcionVentaRepositoryTests()
    {
        _repo = new OpcionVentaRepository(_sqlExecutor.Object);
    }

    [Fact]
    public async Task ObtenerCategoriasAsync_ConsultaObtenerCategoriasDeVenta()
    {
        await _repo.ObtenerCategoriasAsync();

        _sqlExecutor.Verify(s => s.QueryAsync<CategoriaVentaResponse>("ObtenerCategoriasDeVenta", null, It.IsAny<string>(), It.IsAny<CommandType>()), Times.Once);
    }

    [Fact]
    public async Task ObtenerOpcionesPorCategoriaAsync_EnviaIdCategoria()
    {
        await _repo.ObtenerOpcionesPorCategoriaAsync(4);

        _sqlExecutor.Verify(s => s.QueryAsync<OpcionVentaResponse>("ObtenerOpcionesDeVentaPorCategoria",
            It.Is<object>(p => (int)AnonymousObjectAssert.Prop(p, "IdCategoria")! == 4),
            It.IsAny<string>(), It.IsAny<CommandType>()), Times.Once);
    }

    private void ConfigurarTransaccion<T>()
        => _sqlExecutor
            .Setup(s => s.ExecuteInTransactionAsync(It.IsAny<Func<ISqlExecutor, Task<T>>>(), It.IsAny<string>(), It.IsAny<IsolationLevel>()))
            .Returns<Func<ISqlExecutor, Task<T>>, string, IsolationLevel>((operacion, _, _) => operacion(_sqlExecutor.Object));

    [Fact]
    public async Task AgregarAsync_SinCabys_NoLlamaActualizarCabys()
    {
        ConfigurarTransaccion<AgregarOpcionVentaResponse>();
        _sqlExecutor.Setup(s => s.QueryFirstOrDefaultAsync<AgregarOpcionVentaResponse>("AgregarOpcionDeVenta", It.IsAny<object>(), It.IsAny<string>(), It.IsAny<CommandType>()))
            .ReturnsAsync(new AgregarOpcionVentaResponse { IdOpcionVenta = 90, Mensaje = "ok" });

        var resultado = await _repo.AgregarAsync(new NewOpcionVentaRequest { Codigo = "0090", Opcion = "Prueba", UnidadMedida = "m³", Categoria = 1 });

        Assert.Equal(90, resultado.IdOpcionVenta);
        _sqlExecutor.Verify(s => s.ExecuteSpWithOutputAsync("ActualizarCabysEnOpcionDeVenta", It.IsAny<object>(), It.IsAny<string>(), It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task AgregarAsync_ConCabys_AsignaElCabysAlProductoRecienCreado()
    {
        ConfigurarTransaccion<AgregarOpcionVentaResponse>();
        _sqlExecutor.Setup(s => s.QueryFirstOrDefaultAsync<AgregarOpcionVentaResponse>("AgregarOpcionDeVenta", It.IsAny<object>(), It.IsAny<string>(), It.IsAny<CommandType>()))
            .ReturnsAsync(new AgregarOpcionVentaResponse { IdOpcionVenta = 91, Mensaje = "ok" });
        _sqlExecutor.Setup(s => s.ExecuteSpWithOutputAsync("ActualizarCabysEnOpcionDeVenta", It.IsAny<object>(), It.IsAny<string>(), It.IsAny<string>()))
            .ReturnsAsync((1, "ok"));

        await _repo.AgregarAsync(new NewOpcionVentaRequest { Codigo = "0091", Opcion = "Prueba", UnidadMedida = "m³", Categoria = 1, CodigoCabys = "1531002000000", DetalleCabys = "Arena natural" });

        _sqlExecutor.Verify(s => s.ExecuteSpWithOutputAsync("ActualizarCabysEnOpcionDeVenta",
            It.Is<object>(p =>
                (int)AnonymousObjectAssert.Prop(p, "IdOpcionVenta")! == 91 &&
                (string)AnonymousObjectAssert.Prop(p, "CodigoCabys")! == "1531002000000"),
            It.IsAny<string>(), It.IsAny<string>()), Times.Once);
    }

    [Fact]
    public async Task AgregarAsync_CuandoElSpNoDevuelveId_Lanza()
    {
        ConfigurarTransaccion<AgregarOpcionVentaResponse>();
        _sqlExecutor.Setup(s => s.QueryFirstOrDefaultAsync<AgregarOpcionVentaResponse>("AgregarOpcionDeVenta", It.IsAny<object>(), It.IsAny<string>(), It.IsAny<CommandType>()))
            .ReturnsAsync((AgregarOpcionVentaResponse?)null);

        await Assert.ThrowsAsync<InvalidOperationException>(() =>
            _repo.AgregarAsync(new NewOpcionVentaRequest { Codigo = "0099", Opcion = "Prueba", UnidadMedida = "m³", Categoria = 1 }));
    }

    [Fact]
    public async Task ActualizarAsync_CuandoFalla_NoIntentaActualizarElCabys()
    {
        ConfigurarTransaccion<(int, string)>();
        _sqlExecutor.Setup(s => s.ExecuteSpWithOutputAsync("ActualizarOpcionDeVenta", It.IsAny<object>(), It.IsAny<string>(), It.IsAny<string>()))
            .ReturnsAsync((0, "El código ya existe"));

        var (rows, _) = await _repo.ActualizarAsync(new UpdateOpcionVentaRequest { IdOpcionVenta = 1, Codigo = "0001", Opcion = "X", UnidadMedida = "m³", Categoria = 1 });

        Assert.Equal(0, rows);
        _sqlExecutor.Verify(s => s.ExecuteSpWithOutputAsync("ActualizarCabysEnOpcionDeVenta", It.IsAny<object>(), It.IsAny<string>(), It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task ActualizarAsync_CuandoTieneExito_TambienActualizaElCabys()
    {
        ConfigurarTransaccion<(int, string)>();
        _sqlExecutor.Setup(s => s.ExecuteSpWithOutputAsync("ActualizarOpcionDeVenta", It.IsAny<object>(), It.IsAny<string>(), It.IsAny<string>()))
            .ReturnsAsync((1, "ok"));
        _sqlExecutor.Setup(s => s.ExecuteSpWithOutputAsync("ActualizarCabysEnOpcionDeVenta", It.IsAny<object>(), It.IsAny<string>(), It.IsAny<string>()))
            .ReturnsAsync((1, "ok"));

        await _repo.ActualizarAsync(new UpdateOpcionVentaRequest { IdOpcionVenta = 1, Codigo = "0001", Opcion = "X", UnidadMedida = "m³", Categoria = 1, CodigoCabys = "123" });

        _sqlExecutor.Verify(s => s.ExecuteSpWithOutputAsync("ActualizarCabysEnOpcionDeVenta", It.IsAny<object>(), It.IsAny<string>(), It.IsAny<string>()), Times.Once);
    }

    [Fact]
    public async Task ActivarAsync_LlamaActivarOpcionDeVenta()
    {
        await _repo.ActivarAsync(5);

        _sqlExecutor.Verify(s => s.ExecuteSpWithOutputAsync("ActivarOpcionDeVenta",
            It.Is<object>(p => (int)AnonymousObjectAssert.Prop(p, "idOpcionVenta")! == 5),
            It.IsAny<string>(), It.IsAny<string>()), Times.Once);
    }

    [Fact]
    public async Task DesactivarAsync_LlamaEliminarOpcionDeVenta()
    {
        await _repo.DesactivarAsync(5);

        _sqlExecutor.Verify(s => s.ExecuteSpWithOutputAsync("EliminarOpcionDeVenta",
            It.Is<object>(p => (int)AnonymousObjectAssert.Prop(p, "idOpcionVenta")! == 5),
            It.IsAny<string>(), It.IsAny<string>()), Times.Once);
    }
}
