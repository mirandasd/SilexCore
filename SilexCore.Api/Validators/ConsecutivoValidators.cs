using FluentValidation;
using SilexCore.Domain.Dtos;

namespace SilexCore.Api.Validators;

public class ActualizarConsecutivoRequestValidator : AbstractValidator<ActualizarConsecutivoRequest>
{
    public ActualizarConsecutivoRequestValidator()
    {
        // El consecutivo va dentro de la clave de 50 dígitos (10 dígitos para el número)
        // y arranca en 1: 0 o negativo generaría una clave inválida ante Hacienda.
        RuleFor(x => x.Consecutivo)
            .InclusiveBetween(1, int.MaxValue).WithMessage("El consecutivo debe ser un número mayor que cero.");
    }
}
