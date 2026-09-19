using FluentValidation;
using SilexCore.Domain.Dtos;

namespace SilexCore.Api.Validators;

// Largos de tbl_usuario_perfil: nombre 150, email 150, telefono 20, cargo 100, foto_url 300, rol 50.
public class RegistrarUsuarioRequestValidator : AbstractValidator<RegistrarUsuarioRequest>
{
    public RegistrarUsuarioRequestValidator()
    {
        RuleFor(x => x.NombrePersona).Requerido("El nombre", 150);
        RuleFor(x => x.Email).Email();
        RuleFor(x => x.Rol).Requerido("El rol", 50);
        RuleFor(x => x.Telefono).Opcional("El teléfono", 20);
        RuleFor(x => x.Cargo).Opcional("El cargo", 100);
    }
}

public class ActualizarPerfilRequestValidator : AbstractValidator<ActualizarPerfilRequest>
{
    public ActualizarPerfilRequestValidator()
    {
        RuleFor(x => x.IdUsuario).GreaterThan(0).WithMessage("El usuario es requerido.");
        RuleFor(x => x.Nombre).Requerido("El nombre", 150);
        RuleFor(x => x.Telefono).Opcional("El teléfono", 20);
        RuleFor(x => x.Cargo).Opcional("El cargo", 100);
        RuleFor(x => x.FotoUrl).Opcional("La URL de la foto", 300);
    }
}
