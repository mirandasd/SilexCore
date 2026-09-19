using System.Reflection;
using MySql.Data.MySqlClient;
using SilexCore.Api.ErrorHandling;

namespace SilexCore.Tests;

public class ErroresHttpTests
{
    // MySqlException no tiene un constructor público (mensaje, número): se arma como lo hace el driver.
    private static MySqlException MySql(string mensaje, int numero)
    {
        var ctor = typeof(MySqlException)
            .GetConstructors(BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic)
            .First(c =>
            {
                var p = c.GetParameters();
                return p.Length == 2 && p[0].ParameterType == typeof(string) && p[1].ParameterType == typeof(int);
            });
        return (MySqlException)ctor.Invoke([mensaje, numero]);
    }

    [Fact]
    public void ElSignalDeUnProcedimiento_SeDevuelveComoMensajeParaLaPersona()
    {
        var ex = MySql("Ya existe otro cliente con esa identificación: KERLING SOCIEDAD ANONIMA (id 1180).", 1644);

        Assert.Equal("Ya existe otro cliente con esa identificación: KERLING SOCIEDAD ANONIMA (id 1180).", ErroresHttp.MensajeDeReglaDeNegocio(ex));
    }

    [Theory]
    [InlineData(1062)] // llave duplicada
    [InlineData(1451)] // llave foránea
    [InlineData(1213)] // deadlock
    public void OtrosErroresDeBaseDeDatos_NoSeMuestranALaPersona(int numero)
        => Assert.Null(ErroresHttp.MensajeDeReglaDeNegocio(MySql("detalle técnico de la base de datos", numero)));

    [Fact]
    public void UnaExcepcionQueNoEsDeMySql_NoEsReglaDeNegocio()
    {
        Assert.Null(ErroresHttp.MensajeDeReglaDeNegocio(new NullReferenceException("Object reference not set to an instance of an object.")));
        Assert.Null(ErroresHttp.MensajeDeReglaDeNegocio(new InvalidOperationException("otra cosa")));
    }

    [Fact]
    public void ElSignalSinMensaje_NoSeDevuelveVacio()
        => Assert.Null(ErroresHttp.MensajeDeReglaDeNegocio(MySql("", 1644)));
}
