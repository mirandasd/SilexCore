using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Persistence;

public interface IUsuarioRepository
{
    Task<(int RowsAffected, string Mensaje)> AgregarUsuarioAsync(string authUserId, RegistrarUsuarioRequest usuario);
    Task<(int RowsAffected, string Mensaje)> ActualizarPerfilAsync(ActualizarPerfilRequest perfil);
    Task<PerfilUsuarioResponse?> ObtenerPerfilPorIdAsync(int idUsuario);
    Task<PerfilUsuarioResponse?> ObtenerPerfilPorEmailAsync(string email);
    Task<IEnumerable<PerfilUsuarioResponse>> ListarUsuariosAsync();
    Task<IEnumerable<NegocioResponse>> ListarNegociosAsync();
    Task<EntidadReporteResponse?> ObtenerEntidadReporteAsync(int idEntidad);
    Task<ConfiguracionDocumentoResponse?> ObtenerConfiguracionDocumentoAsync();

    // Vive en sw_procesos (SP_ObtenerPathParaAlmacenarArchivosPorNegocio), no en
    // sw_administracion como el resto de este repositorio -- InvoicingService ya
    // lo usa así (misma ruta base que XML/Respuesta) para archivar el PDF en la
    // misma convención de carpetas.
    Task<string?> ObtenerRutaBaseArchivosAsync(int idEntidad);
}
