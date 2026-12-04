using System.Net;
using Refit;
using SilexCore.Infrastructure.Helpers;

namespace SilexCore.Tests;

public class RefitErrorHelperTests
{
    private static async Task<ApiException> ExcepcionConCuerpo(string cuerpoJson, HttpStatusCode codigo = HttpStatusCode.BadRequest)
    {
        var respuesta = new HttpResponseMessage(codigo) { Content = new StringContent(cuerpoJson) };
        return await ApiException.Create(
            new HttpRequestMessage(HttpMethod.Put, "http://localhost/api/internal/auth/changePassword"),
            HttpMethod.Put,
            respuesta,
            new RefitSettings());
    }

    [Fact]
    public async Task ExtraerDetalle_ConMensajeYErrores_LosUneEnUnSoloTexto()
    {
        // Caso real: AuthService devuelve "mensaje" genérico y el motivo real (de
        // Identity, ej. la política de contraseñas) en "errores" -- antes se perdía.
        var error = await ExcepcionConCuerpo(
            """{"mensaje":"No se pudo cambiar la contraseña.","errores":["Passwords must have at least one non alphanumeric character."]}""");

        var detalle = RefitErrorHelper.ExtraerDetalle(error, "Bad Request");

        Assert.Equal("No se pudo cambiar la contraseña. Passwords must have at least one non alphanumeric character.", detalle);
    }

    [Fact]
    public async Task ExtraerDetalle_SoloConMensaje_DevuelveElMensaje()
    {
        var error = await ExcepcionConCuerpo("""{"mensaje":"Ya existe un perfil con ese correo"}""");

        Assert.Equal("Ya existe un perfil con ese correo", RefitErrorHelper.ExtraerDetalle(error, "Bad Request"));
    }

    [Fact]
    public async Task ExtraerDetalle_CuerpoNoEsJson_CaeAlMensajeGenerico()
    {
        var error = await ExcepcionConCuerpo("<html>502 Bad Gateway</html>");

        var detalle = RefitErrorHelper.ExtraerDetalle(error, "Bad Gateway");

        Assert.False(string.IsNullOrWhiteSpace(detalle));
    }

    [Fact]
    public void ExtraerDetalle_SinExcepcion_UsaElReasonPhrase()
        => Assert.Equal("Service Unavailable", RefitErrorHelper.ExtraerDetalle(null, "Service Unavailable"));
}
