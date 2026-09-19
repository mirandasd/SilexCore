namespace SilexCore.Api;

public static class ZonaHoraria
{
    // Costa Rica es UTC-6 todo el año. La fecha de emisión de los documentos sale del reloj del servidor.
    public static readonly TimeSpan DesfaseCostaRica = TimeSpan.FromHours(-6);

    public static bool EsHoraDeCostaRica(TimeSpan desfaseDelServidor) => desfaseDelServidor == DesfaseCostaRica;
}
