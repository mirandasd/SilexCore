#nullable disable
using FluentValidation;
using SilexCore.Domain.Dtos;

namespace SilexCore.Api.Validators;

// Mismas reglas de contraseña que AuthService (mínimo 6): este API solo las reenvía,
// pero rechazarlas acá evita un viaje de red por un dato que ya se sabe inválido.
internal static class ReglasAutenticacion
{
    public static IRuleBuilderOptions<T, string?> Email<T>(this IRuleBuilder<T, string?> regla)
        => regla
            .Must(v => !string.IsNullOrWhiteSpace(v)).WithMessage("El correo electrónico es requerido.")
            .Must(v => v is null || v.Length <= 150).WithMessage("El correo electrónico no puede superar los 150 caracteres.")
            .CorreoValido("correo electrónico");

    public static IRuleBuilderOptions<T, string?> NuevaPassword<T>(this IRuleBuilder<T, string?> regla)
        => regla
            .Must(v => !string.IsNullOrEmpty(v)).WithMessage("La nueva contraseña es requerida.")
            .Must(v => v is null || v.Length >= 6).WithMessage("La nueva contraseña debe tener al menos 6 caracteres.")
            .Must(v => v is null || v.Length <= 128).WithMessage("La nueva contraseña no puede superar los 128 caracteres.");
}

public class LoginRequestValidator : AbstractValidator<LoginRequest>
{
    public LoginRequestValidator()
    {
        RuleFor(x => x.Email).Email();
        RuleFor(x => x.Password).NotEmpty().WithMessage("La contraseña es requerida.");
    }
}

public class RefreshTokenRequestValidator : AbstractValidator<RefreshTokenRequest>
{
    public RefreshTokenRequestValidator()
    {
        RuleFor(x => x.Email).Email();
        RuleFor(x => x.RefreshToken).NotEmpty().WithMessage("El token de sesión es requerido.");
    }
}

public class OlvidePasswordRequestValidator : AbstractValidator<OlvidePasswordRequest>
{
    public OlvidePasswordRequestValidator()
    {
        RuleFor(x => x.Email).Email();
    }
}

public class RestablecerPasswordRequestValidator : AbstractValidator<RestablecerPasswordRequest>
{
    public RestablecerPasswordRequestValidator()
    {
        RuleFor(x => x.Email).Email();
        RuleFor(x => x.ResetToken).NotEmpty().WithMessage("El token de recuperación es requerido.");
        RuleFor(x => x.NewPassword).NuevaPassword();
    }
}

public class CambiarPasswordRequestValidator : AbstractValidator<CambiarPasswordRequest>
{
    public CambiarPasswordRequestValidator()
    {
        RuleFor(x => x.CurrentPassword).NotEmpty().WithMessage("La contraseña actual es requerida.");
        RuleFor(x => x.NewPassword).NuevaPassword()
            .NotEqual(x => x.CurrentPassword).WithMessage("La nueva contraseña debe ser diferente a la actual.");
    }
}
