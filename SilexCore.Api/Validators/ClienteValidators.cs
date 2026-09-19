using FluentValidation;
using SilexCore.Domain.Dtos;

namespace SilexCore.Api.Validators;

// Largos de sw_cliente.cliente: Identificacion 20, Nombre 150, CodigoPais 3, Telefono 20,
// Direccion 300, Correo 150. El correo es opcional (hay clientes sin correo), pero si
// viene tiene que ser válido: es a donde llega la notificación y va al XML de Hacienda.
public abstract class ClienteBaseValidator<T> : AbstractValidator<T> where T : Cliente
{
    protected ClienteBaseValidator()
    {
        RuleFor(x => x.IdTipoIdentificacion).GreaterThan(0).WithMessage("El tipo de identificación es requerido.");
        RuleFor(x => x.Identificacion).Requerido("La identificación", 20);
        RuleFor(x => x.Nombre).Requerido("El nombre del cliente", 150);
        RuleFor(x => x.Correo).Opcional("El correo", 150);
        When(x => !string.IsNullOrWhiteSpace(x.Correo), () => RuleFor(x => x.Correo).CorreoValido());
        RuleFor(x => x.CodigoPais).Opcional("El código de país", 3);
        RuleFor(x => x.Telefono).Opcional("El teléfono", 20);
        RuleFor(x => x.Direccion).Opcional("La dirección", 300);
        RuleFor(x => x.IdProvincia).GreaterThanOrEqualTo(0).WithMessage("La provincia no es válida.");
        RuleFor(x => x.IdCanton).GreaterThanOrEqualTo(0).WithMessage("El cantón no es válido.");
        RuleFor(x => x.IdDistrito).GreaterThanOrEqualTo(0).WithMessage("El distrito no es válido.");
    }
}

public class NewClienteRequestValidator : ClienteBaseValidator<NewClienteRequest> { }

public class UpdateClienteRequestValidator : ClienteBaseValidator<UpdateClienteRequest>
{
    public UpdateClienteRequestValidator()
    {
        RuleFor(x => x.IdCliente).GreaterThan(0).WithMessage("El cliente es requerido.");
    }
}

public class NewClienteRegimenRequestValidator : AbstractValidator<NewClienteRegimenRequest>
{
    public NewClienteRegimenRequestValidator()
    {
        RuleFor(x => x.IdCliente).GreaterThan(0).WithMessage("El cliente es requerido.");
        RuleFor(x => x.Codigo).GreaterThanOrEqualTo(0).WithMessage("El código de régimen no es válido.");
    }
}

// Largos de actividades/regimen (sw_cliente): descripcion 500, tipo 10, codigo 10. Se limita la cantidad
// para frenar un cuerpo absurdo; un contribuyente real tiene unas pocas actividades.
public class ActualizarDatosHaciendaRequestValidator : AbstractValidator<ActualizarDatosHaciendaRequest>
{
    public ActualizarDatosHaciendaRequestValidator()
    {
        When(x => x.Regimen is not null, () =>
        {
            RuleFor(x => x.Regimen!.Codigo).GreaterThanOrEqualTo(0).WithMessage("El código de régimen no es válido.");
            RuleFor(x => x.Regimen!.Descripcion).Opcional("La descripción del régimen", 500);
        });

        RuleFor(x => x.Actividades)
            .NotNull().WithMessage("La lista de actividades es requerida.")
            .Must(a => a is null || a.Count <= 100).WithMessage("Un cliente no puede tener más de 100 actividades.");

        RuleForEach(x => x.Actividades).ChildRules(actividad =>
        {
            actividad.RuleFor(a => a.Codigo).Requerido("El código de la actividad", 10);
            actividad.RuleFor(a => a.Tipo).Opcional("El tipo de la actividad", 10);
            actividad.RuleFor(a => a.Descripcion).Opcional("La descripción de la actividad", 500);
        });
    }
}

public class NewClienteActividadRequestValidator : AbstractValidator<NewClienteActividadRequest>
{
    public NewClienteActividadRequestValidator()
    {
        RuleFor(x => x.IdCliente).GreaterThan(0).WithMessage("El cliente es requerido.");
        RuleFor(x => x.Codigo).Must(c => !string.IsNullOrWhiteSpace(c)).WithMessage("El código de la actividad es requerido.");
    }
}
