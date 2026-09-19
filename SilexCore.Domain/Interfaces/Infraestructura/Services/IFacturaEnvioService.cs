using SilexCore.Domain.Dtos;

namespace SilexCore.Domain.Interfaces.Infraestructura.Services;

// Envía una factura ya registrada a Hacienda vía InvoicingService (firma + envío)
// y persiste el resultado (Clave/Estado/rutas) en facturacionfacturahst.
public interface IFacturaEnvioService
{
    Task<EnviarFacturaResult> EnviarFacturaAsync(int idFactura);

    // Solo consulta el estado actual en Hacienda (GET, sin reenviar nada ni
    // tocar facturacionfacturahst) -- para el botón "Validar" sobre un
    // documento Pendiente que ya se envió y podría seguir "procesando".
    Task<ValidarFacturaResult> ValidarEstadoFacturaAsync(int idFactura);
}
