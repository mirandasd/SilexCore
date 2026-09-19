using FluentValidation;
using SilexCore.Domain.Dtos;

namespace SilexCore.Api.Validators;

// tbl_opcion_venta: codigo 5, opcion 200, unidad_medida 5, codigoCabys 13, detalleCabys 255.
public class NewOpcionVentaRequestValidator : AbstractValidator<NewOpcionVentaRequest>
{
    public NewOpcionVentaRequestValidator()
    {
        RuleFor(x => x.Opcion).Requerido("El nombre del producto", 200);
        RuleFor(x => x.UnidadMedida).Requerido("La unidad de medida", 5);
        RuleFor(x => x.IdUnidadMedida).GreaterThan(0).WithMessage("La unidad de medida es requerida.");
        RuleFor(x => x.Categoria).GreaterThan(0).WithMessage("La categoría es requerida.");
        When(x => !string.IsNullOrWhiteSpace(x.CodigoCabys), () => RuleFor(x => x.CodigoCabys).CodigoCabys());
        RuleFor(x => x.DetalleCabys).Opcional("El detalle CABYS", 255);
    }
}

public class UpdateOpcionVentaRequestValidator : AbstractValidator<UpdateOpcionVentaRequest>
{
    public UpdateOpcionVentaRequestValidator()
    {
        RuleFor(x => x.IdOpcionVenta).GreaterThan(0).WithMessage("El producto es requerido.");
        RuleFor(x => x.Codigo).Requerido("El código del producto", 5);
        RuleFor(x => x.Opcion).Requerido("El nombre del producto", 200);
        RuleFor(x => x.UnidadMedida).Requerido("La unidad de medida", 5);
        RuleFor(x => x.IdUnidadMedida).GreaterThan(0).WithMessage("La unidad de medida es requerida.");
        RuleFor(x => x.Categoria).GreaterThan(0).WithMessage("La categoría es requerida.");
        When(x => !string.IsNullOrWhiteSpace(x.CodigoCabys), () => RuleFor(x => x.CodigoCabys).CodigoCabys());
        RuleFor(x => x.DetalleCabys).Opcional("El detalle CABYS", 255);
    }
}

public class ProduccionMaterialRequestValidator : AbstractValidator<ProduccionMaterialRequest>
{
    // Producción diaria en m³: muy por encima de cualquier valor real, solo frena errores de digitación.
    private const decimal MaximoPorMaterial = 10_000_000m;

    public ProduccionMaterialRequestValidator()
    {
        RuleFor(x => x.IdEntidad).GreaterThan(0).WithMessage("El negocio es requerido.");
        RuleFor(x => x.Fecha)
            .Must(f => f.Year >= 2000).WithMessage("La fecha de producción no es válida.")
            .Must(f => f.Date <= DateTime.Today.AddDays(1)).WithMessage("La fecha de producción no puede ser futura.");
        RuleFor(x => x.PiedraCuarta).InclusiveBetween(0, MaximoPorMaterial).WithMessage("La cantidad de Piedra Cuarta no es válida.");
        RuleFor(x => x.PolvoPiedra).InclusiveBetween(0, MaximoPorMaterial).WithMessage("La cantidad de Polvo de Piedra no es válida.");
        RuleFor(x => x.Arena).InclusiveBetween(0, MaximoPorMaterial).WithMessage("La cantidad de Arena no es válida.");
        RuleFor(x => x.Lastre).InclusiveBetween(0, MaximoPorMaterial).WithMessage("La cantidad de Lastre no es válida.");
    }
}

// FluentValidation no aplica el validador del tipo base a un tipo derivado: se incluye a mano.
public class ActualizarProduccionMaterialRequestValidator : AbstractValidator<ActualizarProduccionMaterialRequest>
{
    public ActualizarProduccionMaterialRequestValidator()
    {
        Include(new ProduccionMaterialRequestValidator());
        RuleFor(x => x.IdProduccion).GreaterThan(0).WithMessage("El registro de producción es requerido.");
    }
}
