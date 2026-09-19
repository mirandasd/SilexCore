using FluentValidation;
using SilexCore.Domain.Dtos;

namespace SilexCore.Api.Validators;

// tbl_nota.detalle: 180.
public class RegistrarNotaCreditoRequestValidator : AbstractValidator<RegistrarNotaCreditoRequest>
{
    public RegistrarNotaCreditoRequestValidator()
    {
        RuleFor(x => x.IdEntidad).GreaterThan(0).WithMessage("El negocio es requerido.");
        RuleFor(x => x.IdFactura).GreaterThan(0).WithMessage("La factura de referencia es requerida.");
        RuleFor(x => x.IdAccion).GreaterThan(0).WithMessage("La acción sobre la factura es requerida.");
        // Hacienda exige la razón en la información de referencia de la nota.
        RuleFor(x => x.Detalle).Requerido("El motivo de la nota de crédito", 180);
    }
}

// tbl_recepcion_documento: clave_documento 50 (la clave de Hacienda tiene exactamente 50 dígitos), detalle 80.
public class RecepcionRequestValidator : AbstractValidator<RecepcionRequest>
{
    public RecepcionRequestValidator()
    {
        RuleFor(x => x.IdEntidad).GreaterThan(0).WithMessage("El negocio es requerido.");
        RuleFor(x => x.NombreEmisor).Requerido("El nombre del emisor", 150);
        RuleFor(x => x.TipoIdentificacion).Requerido("El tipo de identificación del emisor", 2);
        RuleFor(x => x.Identificacion).Requerido("La identificación del emisor", 20);
        RuleFor(x => x.IdTipocomprobante).GreaterThan(0).WithMessage("El tipo de comprobante es requerido.");
        RuleFor(x => x.Clave)
            .Must(c => !string.IsNullOrWhiteSpace(c)).WithMessage("La clave del documento es requerida.")
            .Must(c => string.IsNullOrWhiteSpace(c) || (c.Trim().Length == 50 && c.Trim().All(char.IsAsciiDigit)))
            .WithMessage("La clave del documento debe tener exactamente 50 dígitos.");
        RuleFor(x => x.Impuesto).GreaterThanOrEqualTo(0).WithMessage("El impuesto no puede ser negativo.");
        RuleFor(x => x.ImpuestoAcreditar).GreaterThanOrEqualTo(0).WithMessage("El impuesto a acreditar no puede ser negativo.");
        RuleFor(x => x.GastoAplicable).GreaterThanOrEqualTo(0).WithMessage("El gasto aplicable no puede ser negativo.");
        RuleFor(x => x.Total).GreaterThanOrEqualTo(0).WithMessage("El total no puede ser negativo.");
        RuleFor(x => x.IdMoneda).GreaterThan(0).WithMessage("La moneda es requerida.");
        RuleFor(x => x.MonedaValor).GreaterThan(0).WithMessage("El tipo de cambio debe ser mayor que cero.");
        RuleFor(x => x.Detalle).Requerido("El detalle", 80);
        RuleFor(x => x.IdEstadoRecepcion).GreaterThan(0).WithMessage("La respuesta de la recepción (aceptar/rechazar) es requerida.");
        RuleFor(x => x.IdCondicionImpuesto).GreaterThan(0).WithMessage("La condición del impuesto es requerida.");
    }
}
