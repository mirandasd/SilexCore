using System.Globalization;
using FluentValidation;
using SilexCore.Domain.Dtos;

namespace SilexCore.Api.Validators;

// Largos de las tablas reales: tbl_factura (plazo_credito 10, CodigoActividad 10, detalle 300),
// tbl_factura_detalle (medida_comercial 13, detalle 150, naturaleza_descuento 80),
// tbl_exoneracion (numero_documento 20, tipoAutorizacion 100, fechas 20).
public class RegistrarFacturaRequestValidator : AbstractValidator<RegistrarFacturaRequest>
{
    // Hacienda acepta hasta 1000 líneas de detalle por comprobante.
    private const int MaximoLineas = 1000;

    public RegistrarFacturaRequestValidator()
    {
        RuleFor(x => x.IdEntidad).GreaterThan(0).WithMessage("El negocio es requerido.");
        RuleFor(x => x.IdTipoComprobante).GreaterThan(0).WithMessage("El tipo de comprobante es requerido.");
        RuleFor(x => x.CodigoActividad).Requerido("La actividad comercial", 10);
        RuleFor(x => x.IdCondicionVenta).GreaterThan(0).WithMessage("La condición de venta es requerida.");
        RuleFor(x => x.PlazoCredito).Opcional("El plazo de crédito", 10);
        RuleFor(x => x.IdMoneda).GreaterThan(0).WithMessage("La moneda es requerida.");
        RuleFor(x => x.MonedaValor).GreaterThan(0).WithMessage("El tipo de cambio debe ser mayor que cero.");
        RuleFor(x => x.IdMedioPago).GreaterThan(0).WithMessage("El medio de pago es requerido.");
        RuleFor(x => x.PagoCliente).GreaterThanOrEqualTo(0).WithMessage("El monto pagado no puede ser negativo.");
        RuleFor(x => x.VueltoCliente).GreaterThanOrEqualTo(0).WithMessage("El vuelto no puede ser negativo.");
        RuleFor(x => x.Detalle).Opcional("Las observaciones", 300);

        RuleFor(x => x.Cliente)
            .NotNull().WithMessage("La factura debe incluir los datos del cliente.")
            .SetValidator(new ClienteFacturaRequestValidator());

        RuleFor(x => x.Lineas)
            .NotEmpty().WithMessage("La factura debe tener al menos una línea de detalle.")
            .Must(l => l.Count <= MaximoLineas).WithMessage($"Una factura no puede tener más de {MaximoLineas} líneas.");
        RuleForEach(x => x.Lineas).SetValidator(new AgregarDetalleFacturaRequestValidator());
    }
}

// IdCliente > 0: ya existe (solo se usa el id, más un correo opcional a corregir). IdCliente = 0:
// cliente nuevo (típico de uno recién encontrado en Hacienda), se crea con estos datos.
public class ClienteFacturaRequestValidator : AbstractValidator<ClienteFacturaRequest>
{
    public ClienteFacturaRequestValidator()
    {
        RuleFor(x => x.IdCliente).GreaterThanOrEqualTo(0).WithMessage("El cliente no es válido.");

        When(x => x.IdCliente == 0, () =>
        {
            RuleFor(x => x.IdTipoIdentificacion).GreaterThan(0).WithMessage("El tipo de identificación del cliente es requerido.");
            RuleFor(x => x.Identificacion).Requerido("La identificación del cliente", 20);
            RuleFor(x => x.Nombre).Requerido("El nombre del cliente", 150);
        });

        // Opcional (hay clientes sin correo), pero si viene tiene que ser válido.
        RuleFor(x => x.Correo).Opcional("El correo", 150);
        When(x => !string.IsNullOrWhiteSpace(x.Correo), () => RuleFor(x => x.Correo).CorreoValido());
    }
}

public class AgregarDetalleFacturaRequestValidator : AbstractValidator<AgregarDetalleFacturaRequest>
{
    public AgregarDetalleFacturaRequestValidator()
    {
        RuleFor(x => x.IdOpcionVenta).GreaterThan(0).WithMessage("Cada línea necesita un producto.");
        RuleFor(x => x.IdCodigoProducto).GreaterThan(0).WithMessage("Cada línea necesita el tipo de código del producto.");
        RuleFor(x => x.IdUnidadMedida).GreaterThan(0).WithMessage("Cada línea necesita una unidad de medida.");
        RuleFor(x => x.IdTipoImpuesto).GreaterThan(0).WithMessage("Cada línea necesita un tipo de impuesto.");
        RuleFor(x => x.IdTipoTarifa).GreaterThan(0).WithMessage("Cada línea necesita una tarifa de impuesto.");
        RuleFor(x => x.CodigoCabys).CodigoCabys();
        RuleFor(x => x.MedidaComercial).Opcional("La medida comercial", 13);
        RuleFor(x => x.Cantidad).GreaterThan(0).WithMessage("La cantidad de cada línea debe ser mayor que cero.")
            .LessThan(10_000_000_000_000m).WithMessage("La cantidad de una línea es demasiado grande.");
        RuleFor(x => x.Precio).GreaterThan(0).WithMessage("El precio de cada línea debe ser mayor que cero.")
            .LessThan(10_000_000_000_000m).WithMessage("El precio de una línea es demasiado grande.");
        RuleFor(x => x.Detalle).Requerido("El detalle de la línea", 150);
        RuleFor(x => x.PorcentajeDescuento).InclusiveBetween(0, 100).WithMessage("El porcentaje de descuento debe estar entre 0 y 100.");
        RuleFor(x => x.NaturalezaDescuento).Opcional("La naturaleza del descuento", 80);
        RuleFor(x => x.IdExoneracion).GreaterThanOrEqualTo(0).WithMessage("La exoneración de la línea no es válida.");

        When(x => x.Exoneracion is not null, () => RuleFor(x => x.Exoneracion!).SetValidator(new ExoneracionRequestValidator()));
    }
}

public class ExoneracionRequestValidator : AbstractValidator<ExoneracionRequest>
{
    public ExoneracionRequestValidator()
    {
        RuleFor(x => x.Identificacion).Requerido("La identificación del cliente de la exoneración", 20);
        RuleFor(x => x.NumeroDocumento).Requerido("El número de documento de la exoneración", 20);
        // Sin tipo de documento la exoneración se guardaría sin tipo (NULL) -- AgregarExoneracionCompleta lo resuelve por código.
        RuleFor(x => x.TipoDocumentoCodigo).Requerido("El tipo de documento de la exoneración", 2);
        // Puntos de tarifa de IVA (0, 1, 2, 4, 8, 13; Hacienda puede traer otros como 9 o 12). El tope real
        // lo pone la tarifa de cada línea, que se valida en el formulario.
        RuleFor(x => x.Porcentaje).InclusiveBetween(0, 100).WithMessage("El porcentaje de exoneración debe estar entre 0 y 100.");
        RuleFor(x => x.TipoAutorizacion).Opcional("El tipo de autorización", 100);
        RuleFor(x => x.Articulo).GreaterThanOrEqualTo(0).WithMessage("El artículo de la exoneración no es válido.");
        RuleFor(x => x.Inciso).GreaterThanOrEqualTo(0).WithMessage("El inciso de la exoneración no es válido.");
        RuleFor(x => x.Autorizacion).GreaterThanOrEqualTo(0).WithMessage("La autorización de la exoneración no es válida.");
        RuleFor(x => x.Anno).InclusiveBetween(0, 2200).WithMessage("El año de la exoneración no es válido.");
        RuleFor(x => x.CodigoProyectoCFIA).GreaterThanOrEqualTo(0).WithMessage("El código de proyecto CFIA no es válido.");

        RuleFor(x => x.FechaEmision).Opcional("La fecha de emisión de la exoneración", 20);
        RuleFor(x => x.FechaVencimiento).Opcional("La fecha de vencimiento de la exoneración", 20);
        When(x => !string.IsNullOrWhiteSpace(x.FechaEmision), () =>
            RuleFor(x => x.FechaEmision).Must(EsFecha).WithMessage("La fecha de emisión de la exoneración no es una fecha válida."));
        When(x => !string.IsNullOrWhiteSpace(x.FechaVencimiento), () =>
            RuleFor(x => x.FechaVencimiento).Must(EsFecha).WithMessage("La fecha de vencimiento de la exoneración no es una fecha válida."));

        // Con CABYS, la exoneración solo aplica a los códigos listados.
        When(x => x.PoseeCabys, () =>
        {
            RuleFor(x => x.Cabys).NotEmpty().WithMessage("Una exoneración con CABYS debe incluir la lista de códigos autorizados.");
            RuleForEach(x => x.Cabys).ChildRules(c =>
                c.RuleFor(i => i.CodigoCabys).CodigoCabys().WithMessage("Un código CABYS de la exoneración debe tener exactamente 13 dígitos."));
        });
    }

    private static bool EsFecha(string? valor)
        => DateTime.TryParse(valor, CultureInfo.InvariantCulture, DateTimeStyles.None, out _);
}

// Body opcional de POST .../notificar: si trae correo de reemplazo, tiene que ser válido.
public class NotificarFacturaRequestValidator : AbstractValidator<NotificarFacturaRequest>
{
    public NotificarFacturaRequestValidator()
    {
        RuleFor(x => x.Correo).Opcional("El correo", 150);
        When(x => !string.IsNullOrWhiteSpace(x.Correo), () => RuleFor(x => x.Correo).CorreoValido());
    }
}
