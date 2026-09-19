using FluentValidation;
using FluentValidation.Results;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using SilexCore.Api.Filters;
using SilexCore.Api.Validators;
using SilexCore.Domain.Dtos;

namespace SilexCore.Tests;

public class ValidatorsTests
{
    private static string[] Errores(ValidationResult r) => [.. r.Errors.Select(e => e.ErrorMessage)];

    // ---------- Factura: el payload que arma silex-app para un cliente que YA existe ----------
    // (registrarFacturaService.ts manda idCliente y deja el resto del cliente vacío).
    private static RegistrarFacturaRequest FacturaValida() => new()
    {
        IdEntidad = 5,
        IdTipoComprobante = 1,
        CodigoActividad = "620100",
        IdCondicionVenta = 1,
        PlazoCredito = null,
        IdMoneda = 1,
        MonedaValor = 1,
        IdMedioPago = 1,
        PagoCliente = 0,
        VueltoCliente = 0,
        Detalle = "",
        Cliente = new ClienteFacturaRequest { IdCliente = 1180, IdTipoIdentificacion = 0, Identificacion = "", Nombre = "", Correo = "" },
        Lineas =
        [
            new AgregarDetalleFacturaRequest
            {
                IdOpcionVenta = 12, IdCodigoProducto = 1, IdUnidadMedida = 4, IdTipoImpuesto = 1, IdTipoTarifa = 8,
                CodigoCabys = "1531002000000", MedidaComercial = "", Cantidad = 20, Precio = 8000,
                Detalle = "Arena natural", PorcentajeDescuento = 0, NaturalezaDescuento = null, IdExoneracion = 0, Exoneracion = null
            }
        ]
    };

    private readonly RegistrarFacturaRequestValidator _factura = new();

    [Fact]
    public void Factura_ConPayloadRealDelFrontend_EsValida()
        => Assert.True(_factura.Validate(FacturaValida()).IsValid);

    [Fact]
    public void Factura_ClienteNuevoDeHacienda_ConSusDatos_EsValida()
    {
        var f = FacturaValida() with
        {
            Cliente = new ClienteFacturaRequest { IdCliente = 0, IdTipoIdentificacion = 1, Identificacion = "603710789", Nombre = "DIEGO MIRANDA", Correo = "diego@correo.com", ActividadCodigo = "620100" }
        };
        Assert.True(_factura.Validate(f).IsValid);
    }

    [Fact]
    public void Factura_ClienteNuevoSinDatos_SeRechaza()
    {
        var f = FacturaValida() with { Cliente = new ClienteFacturaRequest { IdCliente = 0 } };
        var errores = Errores(_factura.Validate(f));
        Assert.Contains(errores, e => e.Contains("tipo de identificación"));
        Assert.Contains(errores, e => e.Contains("identificación del cliente"));
        Assert.Contains(errores, e => e.Contains("nombre del cliente"));
    }

    [Fact]
    public void Factura_SinCorreo_EsValida_ConCorreoMalo_SeRechaza()
    {
        Assert.True(_factura.Validate(FacturaValida() with { Cliente = new ClienteFacturaRequest { IdCliente = 1, Correo = null } }).IsValid);

        var r = _factura.Validate(FacturaValida() with { Cliente = new ClienteFacturaRequest { IdCliente = 1, Correo = "diegoms01@" } });
        Assert.Contains(Errores(r), e => e.Contains("correo") && e.Contains("formato"));
    }

    [Fact]
    public void Factura_SinLineas_SeRechaza()
        => Assert.Contains(Errores(_factura.Validate(FacturaValida() with { Lineas = [] })), e => e.Contains("al menos una línea"));

    [Fact]
    public void Factura_SinCliente_SeRechazaSinExplotar()
    {
        var r = _factura.Validate(FacturaValida() with { Cliente = null! });
        Assert.Contains(Errores(r), e => e.Contains("datos del cliente"));
    }

    [Theory]
    [InlineData("123")]            // corto
    [InlineData("153100200000A")]  // letra
    [InlineData("15310020000000")] // 14 dígitos
    [InlineData(null)]
    public void Factura_LineaConCabysInvalido_SeRechaza(string? cabys)
    {
        var f = FacturaValida();
        f = f with { Lineas = [f.Lineas[0] with { CodigoCabys = cabys }] };
        Assert.Contains(Errores(_factura.Validate(f)), e => e.Contains("CABYS"));
    }

    [Fact]
    public void Factura_LineaConCantidadOPrecioEnCeroONegativo_SeRechaza()
    {
        var f = FacturaValida();
        var errores = Errores(_factura.Validate(f with { Lineas = [f.Lineas[0] with { Cantidad = 0, Precio = -5 }] }));
        Assert.Contains(errores, e => e.Contains("cantidad"));
        Assert.Contains(errores, e => e.Contains("precio"));
    }

    [Fact]
    public void Factura_DetalleDeLineaMasLargoQueLaColumna_SeRechazaConMensajeClaro()
    {
        var f = FacturaValida();
        var errores = Errores(_factura.Validate(f with { Lineas = [f.Lineas[0] with { Detalle = new string('x', 151) }] }));
        Assert.Contains(errores, e => e.Contains("detalle de la línea") && e.Contains("150"));
    }

    [Fact]
    public void Factura_TipoDeCambioOMonedaEnCero_SeRechaza()
    {
        var errores = Errores(_factura.Validate(FacturaValida() with { MonedaValor = 0, IdMoneda = 0 }));
        Assert.Contains(errores, e => e.Contains("tipo de cambio"));
        Assert.Contains(errores, e => e.Contains("moneda"));
    }

    [Fact]
    public void Factura_LineaConExoneracionValida_EsValida_ConExoneracionSinTipo_SeRechaza()
    {
        var f = FacturaValida();
        var exo = new ExoneracionRequest
        {
            Identificacion = "603710789", NumeroDocumento = "AL-00003610-26", CodigoInstitucion = "01", TipoDocumentoCodigo = "03",
            Porcentaje = 13, FechaEmision = "2026-01-27T00:00:00", TipoAutorizacion = "Autorizado por Ley Especial", Articulo = 5, Inciso = 2
        };
        Assert.True(_factura.Validate(f with { Lineas = [f.Lineas[0] with { Exoneracion = exo }] }).IsValid);
        // 0% es una opción válida de la lista (0, 1, 2, 4, 8, 13).
        Assert.True(_factura.Validate(f with { Lineas = [f.Lineas[0] with { Exoneracion = exo with { Porcentaje = 0 } }] }).IsValid);

        var malo = exo with { TipoDocumentoCodigo = "", Porcentaje = 101, FechaEmision = "no-es-fecha" };
        var errores = Errores(_factura.Validate(f with { Lineas = [f.Lineas[0] with { Exoneracion = malo }] }));
        Assert.Contains(errores, e => e.Contains("tipo de documento de la exoneración"));
        Assert.Contains(errores, e => e.Contains("porcentaje de exoneración"));
        Assert.Contains(errores, e => e.Contains("fecha de emisión"));
    }

    [Fact]
    public void Exoneracion_ConCabysPeroSinLista_SeRechaza()
    {
        var exo = new ExoneracionRequest { Identificacion = "1", NumeroDocumento = "AL-1", TipoDocumentoCodigo = "02", Porcentaje = 13, PoseeCabys = true, Cabys = [] };
        Assert.Contains(Errores(new ExoneracionRequestValidator().Validate(exo)), e => e.Contains("lista de códigos"));
    }

    // ---------- Nota / Recepción ----------
    [Fact]
    public void Nota_ConPayloadDelFrontend_EsValida_SinMotivo_SeRechaza()
    {
        var v = new RegistrarNotaCreditoRequestValidator();
        Assert.True(v.Validate(new RegistrarNotaCreditoRequest { IdEntidad = 5, IdFactura = 2710, IdAccion = 1, Detalle = "Devolución de mercadería" }).IsValid);
        Assert.Contains(Errores(v.Validate(new RegistrarNotaCreditoRequest { IdEntidad = 5, IdFactura = 0, IdAccion = 0, Detalle = " " })), e => e.Contains("motivo"));
    }

    private static RecepcionRequest RecepcionValida() => new()
    {
        IdEntidad = 5, NombreEmisor = "ICE", TipoIdentificacion = "02", Identificacion = "4000042139", IdTipocomprobante = 1,
        Clave = "50621042500011028044300100001010000001770100000001", Impuesto = 1300, ImpuestoAcreditar = 1300, GastoAplicable = 0,
        Total = 11300, IdMoneda = 1, MonedaValor = 1, Detalle = "Compra de combustible", IdEstadoRecepcion = 1, IdCondicionImpuesto = 1
    };

    [Fact]
    public void Recepcion_Valida_Pasa_ClaveDeLargoIncorrecto_SeRechaza()
    {
        var v = new RecepcionRequestValidator();
        Assert.True(v.Validate(RecepcionValida()).IsValid);
        Assert.Contains(Errores(v.Validate(RecepcionValida() with { Clave = "123" })), e => e.Contains("50 dígitos"));
        Assert.Contains(Errores(v.Validate(RecepcionValida() with { Detalle = new string('x', 81) })), e => e.Contains("80"));
    }

    // ---------- Cliente / Producto / Usuario / Autenticación ----------
    [Fact]
    public void Cliente_NuevoYActualizar_ReglasBasicas()
    {
        var nuevo = new NewClienteRequest { IdTipoIdentificacion = 1, Identificacion = "603710789", Nombre = "Diego", Correo = "", CodigoPais = "506", Telefono = "88888888" };
        Assert.True(new NewClienteRequestValidator().Validate(nuevo).IsValid);

        var malo = nuevo with { Nombre = "", Correo = "x@", CodigoPais = "5061" };
        var errores = Errores(new NewClienteRequestValidator().Validate(malo));
        Assert.Contains(errores, e => e.Contains("nombre del cliente"));
        Assert.Contains(errores, e => e.Contains("correo"));
        Assert.Contains(errores, e => e.Contains("código de país"));

        var upd = new UpdateClienteRequest { IdCliente = 0, IdTipoIdentificacion = 1, Identificacion = "1", Nombre = "A" };
        Assert.Contains(Errores(new UpdateClienteRequestValidator().Validate(upd)), e => e.Contains("cliente es requerido"));
    }

    [Fact]
    public void Producto_Nuevo_ReglasBasicas()
    {
        var v = new NewOpcionVentaRequestValidator();
        var ok = new NewOpcionVentaRequest { Opcion = "Arena", UnidadMedida = "m³", IdUnidadMedida = 4, Categoria = 1, CodigoCabys = "1531002000000", DetalleCabys = "Arena natural" };
        Assert.True(v.Validate(ok).IsValid);
        Assert.True(v.Validate(ok with { CodigoCabys = null }).IsValid);
        Assert.Contains(Errores(v.Validate(ok with { CodigoCabys = "12" })), e => e.Contains("CABYS"));
        Assert.Contains(Errores(v.Validate(ok with { UnidadMedida = "Metro cúbico" })), e => e.Contains("unidad de medida"));
    }

    [Fact]
    public void Usuario_Registro_Y_Perfil()
    {
        var reg = new RegistrarUsuarioRequestValidator();
        Assert.True(reg.Validate(new RegistrarUsuarioRequest { NombrePersona = "Ana", Email = "ana@correo.com", Rol = "Administrador" }).IsValid);
        Assert.Contains(Errores(reg.Validate(new RegistrarUsuarioRequest { NombrePersona = "", Email = "ana", Rol = "" })), e => e.Contains("correo"));

        var perfil = new ActualizarPerfilRequestValidator();
        Assert.Contains(Errores(perfil.Validate(new ActualizarPerfilRequest { IdUsuario = 0, Nombre = "" })), e => e.Contains("usuario es requerido"));
    }

    [Fact]
    public void Autenticacion_Login_Password_Y_Correo()
    {
        Assert.True(new LoginRequestValidator().Validate(new LoginRequest("a@b.com", "x")).IsValid);
        Assert.Contains(Errores(new LoginRequestValidator().Validate(new LoginRequest("no-es-correo", ""))), e => e.Contains("contraseña"));
        Assert.Contains(Errores(new CambiarPasswordRequestValidator().Validate(new CambiarPasswordRequest("abcdef", "abcdef"))), e => e.Contains("diferente"));
        Assert.Contains(Errores(new RestablecerPasswordRequestValidator().Validate(new RestablecerPasswordRequest("a@b.com", "tok", "123"))), e => e.Contains("6 caracteres"));
    }

    [Fact]
    public void Consecutivo_DebeSerMayorQueCero()
    {
        var v = new ActualizarConsecutivoRequestValidator();
        Assert.True(v.Validate(new ActualizarConsecutivoRequest { Consecutivo = 1 }).IsValid);
        Assert.False(v.Validate(new ActualizarConsecutivoRequest { Consecutivo = 0 }).IsValid);
        Assert.False(v.Validate(new ActualizarConsecutivoRequest { Consecutivo = -3 }).IsValid);
    }

    [Fact]
    public void Produccion_Actualizar_HeredaLasReglasDeLaBase()
    {
        var v = new ActualizarProduccionMaterialRequestValidator();
        var ok = new ActualizarProduccionMaterialRequest { IdProduccion = 3, IdEntidad = 5, Fecha = DateTime.Today, Arena = 10 };
        Assert.True(v.Validate(ok).IsValid);

        var errores = Errores(v.Validate(ok with { IdProduccion = 0, IdEntidad = 0, Arena = -1, Fecha = DateTime.Today.AddDays(30) }));
        Assert.Contains(errores, e => e.Contains("registro de producción"));
        Assert.Contains(errores, e => e.Contains("negocio"));
        Assert.Contains(errores, e => e.Contains("Arena"));
        Assert.Contains(errores, e => e.Contains("futura"));
    }

    [Fact]
    public void Notificar_CorreoDeReemplazo_ValidoOVacio_OkMalo_Rechaza()
    {
        var v = new NotificarFacturaRequestValidator();
        Assert.True(v.Validate(new NotificarFacturaRequest(null)).IsValid);
        Assert.True(v.Validate(new NotificarFacturaRequest("otro@correo.com")).IsValid);
        Assert.False(v.Validate(new NotificarFacturaRequest("otro@")).IsValid);
    }

    // ---------- El filtro ----------
    private static async Task<object?> Ejecutar<T>(ValidationFilter<T> filtro, T? cuerpo) where T : class
    {
        var servicios = new ServiceCollection();
        servicios.AddValidatorsFromAssemblyContaining<ValidationFilter<object>>();
        var http = new DefaultHttpContext { RequestServices = servicios.BuildServiceProvider() };
        var contexto = new DefaultEndpointFilterInvocationContext(http, cuerpo is null ? Array.Empty<object>() : new object[] { cuerpo });
        return await filtro.InvokeAsync(contexto, _ => ValueTask.FromResult<object?>("pasó"));
    }

    [Fact]
    public async Task Filtro_ConCuerpoInvalido_Devuelve400ConTodosLosMensajes()
    {
        var resultado = await Ejecutar(new ValidationFilter<LoginRequest>(), new LoginRequest("", ""));

        var bad = Assert.IsAssignableFrom<IResult>(resultado);
        var http = new DefaultHttpContext { RequestServices = new ServiceCollection().AddLogging().BuildServiceProvider() };
        http.Response.Body = new MemoryStream();
        await bad.ExecuteAsync(http);
        Assert.Equal(400, http.Response.StatusCode);

        http.Response.Body.Position = 0;
        var json = await new StreamReader(http.Response.Body).ReadToEndAsync();
        Assert.Contains("\"mensaje\"", json);
        Assert.Contains("correo electrónico es requerido", json);
        Assert.Contains("contraseña es requerida", json);
    }

    [Fact]
    public async Task Filtro_ConCuerpoValido_DejaPasar()
        => Assert.Equal("pasó", await Ejecutar(new ValidationFilter<LoginRequest>(), new LoginRequest("a@b.com", "x")));

    [Fact]
    public async Task Filtro_SinCuerpo_SegunSeaRequeridoOOpcional()
    {
        var requerido = await Ejecutar(new ValidationFilter<NotificarFacturaRequest>(), null);
        Assert.IsAssignableFrom<IResult>(requerido);

        Assert.Equal("pasó", await Ejecutar(new ValidationFilterOpcional<NotificarFacturaRequest>(), null));
    }
}
