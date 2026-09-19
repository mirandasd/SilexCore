using SilexCore.Api;

namespace SilexCore.Tests;

public class ZonaHorariaTests
{
    [Fact]
    public void UtcMenosSeis_EsHoraDeCostaRica()
        => Assert.True(ZonaHoraria.EsHoraDeCostaRica(TimeSpan.FromHours(-6)));

    [Theory]
    [InlineData(0)]   // UTC: el caso de un contenedor sin TZ
    [InlineData(-5)]
    [InlineData(1)]
    public void OtroDesfase_NoEsHoraDeCostaRica(int horas)
        => Assert.False(ZonaHoraria.EsHoraDeCostaRica(TimeSpan.FromHours(horas)));
}
