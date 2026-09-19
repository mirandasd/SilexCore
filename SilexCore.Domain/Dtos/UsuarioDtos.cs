namespace SilexCore.Domain.Dtos;

// Sin IdEntidad a propósito -- un usuario no pertenece a un negocio
// específico, puede facturar a nombre de cualquiera (ver
// 2026-09-16_usuario_sin_negocio_especifico.sql).
public record RegistrarUsuarioRequest
{
    public string NombrePersona { get; init; } = string.Empty;
    public string Email { get; init; } = string.Empty;
    public string Rol { get; init; } = string.Empty;
    public string? Telefono { get; init; }
    public string? Cargo { get; init; }
}

public record ActualizarPerfilRequest
{
    public int IdUsuario { get; init; }
    public string Nombre { get; init; } = string.Empty;
    public string? Telefono { get; init; }
    public string? Cargo { get; init; }
    public string? FotoUrl { get; init; }
}

public record PerfilUsuarioResponse
{
    public int IdUsuario { get; init; }
    // NULL en usuarios registrados desde que se quitó el campo del alta --
    // usuarios viejos pueden conservar un valor histórico sin significado real.
    public int? IdEntidad { get; init; }
    public string? AuthUserId { get; init; }
    public string Nombre { get; init; } = string.Empty;
    public string Email { get; init; } = string.Empty;
    public string? Telefono { get; init; }
    public string? Cargo { get; init; }
    public string? FotoUrl { get; init; }
    public string Rol { get; init; } = string.Empty;
    public bool Activo { get; init; }
}
