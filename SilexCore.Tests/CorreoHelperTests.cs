using SilexCore.Infrastructure.Helpers;

namespace SilexCore.Tests;

public class CorreoHelperTests
{
    [Theory]
    [InlineData("cliente@correo.com")]
    [InlineData("nombre.apellido@empresa.co.cr")]
    [InlineData("  con.espacios@dominio.com  ")]
    [InlineData("diegoms01@outlook.com")]
    public void EsValido_CorreosBienFormados_DevuelveTrue(string correo)
        => Assert.True(CorreoHelper.EsValido(correo));

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData("diegoms01@")]
    [InlineData("@dominio.com")]
    [InlineData("sin-arroba.com")]
    [InlineData("a@b")]
    [InlineData("a@@b.com")]
    [InlineData("a@b..com")]
    [InlineData("con espacio@dominio.com")]
    [InlineData("a@.com")]
    public void EsValido_CorreosMalFormadosOVacios_DevuelveFalse(string? correo)
        => Assert.False(CorreoHelper.EsValido(correo));
}
