using System.Data;
using Karin.Persistence.Dapper.Interfaces;
using Moq;
using SilexCore.Api.Validators;
using SilexCore.Domain.Dtos;
using SilexCore.Infrastructure.Persistence;
using SilexCore.Tests.TestHelpers;

namespace SilexCore.Tests;

// Completar un cliente anterior a la integración con Hacienda (sin régimen ni actividades) con lo que
// dice Hacienda, sin volver a crearlo.
public class ClienteHaciendaTests
{
    private readonly Mock<ISqlExecutor> _sql = new();
    private readonly ClienteRepository _repo;

    public ClienteHaciendaTests()
    {
        _repo = new ClienteRepository(_sql.Object);

        // Dentro de la transacción el mismo mock hace de "tx", igual que en FacturaRepositoryTests.
        _sql.Setup(s => s.ExecuteInTransactionAsync(It.IsAny<Func<ISqlExecutor, Task<bool>>>(), It.IsAny<string>(), It.IsAny<IsolationLevel>()))
            .Returns<Func<ISqlExecutor, Task<bool>>, string, IsolationLevel>((operacion, _, _) => operacion(_sql.Object));
        _sql.Setup(s => s.ExecuteSpWithOutputAsync(It.IsAny<string>(), It.IsAny<object>(), It.IsAny<string>(), It.IsAny<string>()))
            .ReturnsAsync((1, "ok"));
    }

    private void ClienteExiste(bool existe) =>
        _sql.Setup(s => s.QueryFirstOrDefaultAsync<ClienteResponse>("sw_cliente.ObtenerClientePorId", It.IsAny<object>(), It.IsAny<string>(), It.IsAny<CommandType>()))
            .ReturnsAsync(existe ? new ClienteResponse { IdCliente = 4 } : null);

    private static ActualizarDatosHaciendaRequest DatosHacienda() => new()
    {
        Regimen = new Regimen { Codigo = 1, Descripcion = "Régimen General" },
        Actividades =
        [
            new Actividad { Estado = true, Tipo = "P", Codigo = "620100", Descripcion = "Programación informática" },
            new Actividad { Estado = false, Tipo = "S", Codigo = "471100", Descripcion = "Venta al por menor" },
            new Actividad { Estado = false, Tipo = "S", Codigo = "620100", Descripcion = "Duplicada e inactiva" }, // el código repetido cuenta una vez, y activa gana
        ]
    };

    [Fact]
    public async Task ClienteInexistente_Lanza_YNoEscribeNada()
    {
        ClienteExiste(false);

        await Assert.ThrowsAsync<InvalidOperationException>(() => _repo.ActualizarDatosHaciendaAsync(999, DatosHacienda()));

        _sql.Verify(s => s.ExecuteSpWithOutputAsync(It.IsAny<string>(), It.IsAny<object>(), It.IsAny<string>(), It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task AgregaRegimenYActividadesUnicas_YSincronizaConLosCodigosVigentes()
    {
        ClienteExiste(true);

        await _repo.ActualizarDatosHaciendaAsync(4, DatosHacienda());

        _sql.Verify(s => s.ExecuteSpWithOutputAsync("sw_cliente.AgregarClienteRegimen",
            It.Is<object>(p => (int)AnonymousObjectAssert.Prop(p, "codigo")! == 1 && (int)AnonymousObjectAssert.Prop(p, "idCliente")! == 4),
            It.IsAny<string>(), It.IsAny<string>()), Times.Once);
        _sql.Verify(s => s.ExecuteSpWithOutputAsync("sw_cliente.AgregarClienteActividad", It.IsAny<object>(), It.IsAny<string>(), It.IsAny<string>()), Times.Exactly(2));
        _sql.Verify(s => s.ExecuteSpWithOutputAsync("sw_cliente.SincronizarDatosHaciendaCliente",
            It.Is<object>(p =>
                (int)AnonymousObjectAssert.Prop(p, "pRegimenCodigo")! == 1 &&
                (string)AnonymousObjectAssert.Prop(p, "pCodigosActividades")! == "620100,471100" &&
                (string)AnonymousObjectAssert.Prop(p, "pCodigosActivas")! == "620100"),
            It.IsAny<string>(), It.IsAny<string>()), Times.Once);
    }

    [Fact]
    public async Task SinRegimen_NoLoAgrega_YLoDejaSinTocarEnLaSincronizacion()
    {
        ClienteExiste(true);
        var datos = DatosHacienda() with { Regimen = null };

        await _repo.ActualizarDatosHaciendaAsync(4, datos);

        _sql.Verify(s => s.ExecuteSpWithOutputAsync("sw_cliente.AgregarClienteRegimen", It.IsAny<object>(), It.IsAny<string>(), It.IsAny<string>()), Times.Never);
        _sql.Verify(s => s.ExecuteSpWithOutputAsync("sw_cliente.SincronizarDatosHaciendaCliente",
            It.Is<object>(p => (int)AnonymousObjectAssert.Prop(p, "pRegimenCodigo")! == 0), It.IsAny<string>(), It.IsAny<string>()), Times.Once);
    }

    [Fact]
    public async Task SinActividades_SincronizaConListaVacia_ParaNoBorrarLasQueYaTiene()
    {
        ClienteExiste(true);

        await _repo.ActualizarDatosHaciendaAsync(4, new ActualizarDatosHaciendaRequest { Regimen = DatosHacienda().Regimen });

        _sql.Verify(s => s.ExecuteSpWithOutputAsync("sw_cliente.AgregarClienteActividad", It.IsAny<object>(), It.IsAny<string>(), It.IsAny<string>()), Times.Never);
        _sql.Verify(s => s.ExecuteSpWithOutputAsync("sw_cliente.SincronizarDatosHaciendaCliente",
            It.Is<object>(p => (string)AnonymousObjectAssert.Prop(p, "pCodigosActividades")! == ""), It.IsAny<string>(), It.IsAny<string>()), Times.Once);
    }

    [Fact]
    public void Validador_AceptaUnaConsultaNormal_YRechazaCodigosVaciosOLargos()
    {
        var v = new ActualizarDatosHaciendaRequestValidator();
        Assert.True(v.Validate(DatosHacienda()).IsValid);

        var malo = new ActualizarDatosHaciendaRequest
        {
            Actividades = [new Actividad { Codigo = "", Descripcion = "x" }, new Actividad { Codigo = "12345678901", Descripcion = "y" }]
        };
        var errores = v.Validate(malo).Errors.Select(e => e.ErrorMessage).ToArray();
        Assert.Contains(errores, e => e.Contains("código de la actividad"));
    }
}
