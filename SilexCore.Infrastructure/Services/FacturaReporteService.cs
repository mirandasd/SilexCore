using System.Globalization;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;

namespace SilexCore.Infrastructure.Services;

// Arma los datos de la representación gráfica (PDF/HTML) de una factura y la manda
// a generar vía ReportingService (plantilla "Factura").
public class FacturaReporteService(
    IFacturaRepository facturaRepo,
    IClienteRepository clienteRepo,
    IUsuarioRepository usuarioRepo,
    IImagenReporteService imagenes,
    IReporteService reportes) : IFacturaReporteService
{
    public async Task<(byte[] Contenido, string ContentType)?> GenerarReporteAsync(int idFactura, string formato = "pdf")
    {
        var factura = await facturaRepo.ObtenerFacturaPorIdAsync(idFactura);
        if (factura is null) return null;

        var detalle = await facturaRepo.ObtenerDetalleFacturaPorIdAsync(idFactura);
        var cliente = await clienteRepo.ObtenerClientePorIdAsync(factura.IdCliente);
        var entidad = await usuarioRepo.ObtenerEntidadReporteAsync(factura.IdEntidad);
        var configuracion = await usuarioRepo.ObtenerConfiguracionDocumentoAsync();

        var logoDataUri = await imagenes.ObtenerComoDataUriAsync(entidad?.LogoArchivo);
        var fondoDataUri = await imagenes.ObtenerComoDataUriAsync(entidad?.FondoArchivo);

        var lineas = new List<object>();
        decimal subtotalGeneral = 0, descuentoGeneral = 0, impuestoGeneral = 0, exoneradoGeneral = 0;

        // El impuesto se muestra completo (antes de exonerar) y el monto
        // exonerado por separado -- así el cliente ve las tres cifras: cuánto
        // impuesto aplica en total, cuánto se le exoneró, y cuánto termina
        // pagando neto. Antes solo se mostraba "Gravado" (ya neto) e "Impuesto
        // Neto" con el mismo valor repetido, sin ver nunca el impuesto bruto.
        foreach (var d in detalle)
        {
            var lineaSubtotal = d.Cantidad * d.Precio;
            var lineaDescuento = lineaSubtotal * d.PorcentajeDescuento / 100m;
            var baseImponible = lineaSubtotal - lineaDescuento;
            var impuestoLinea = baseImponible * d.ValorTarifa / 100m;

            var porcentajeExonerado = d.IdExoneracion > 0 ? (d.PorcentajeExoneracion ?? 0) : 0;
            // El porcentaje son PUNTOS DE TARIFA (13 sobre una línea al 13% = todo el impuesto), aplicados
            // sobre la base -- igual que MontoExoneracion en el XML que se manda a Hacienda
            // (SP_ObtenerDetalleServicioXml). Nunca más que el propio impuesto de la línea.
            var exonerado = Math.Min(baseImponible * porcentajeExonerado / 100m, impuestoLinea);

            subtotalGeneral += lineaSubtotal;
            descuentoGeneral += lineaDescuento;
            impuestoGeneral += impuestoLinea;
            exoneradoGeneral += exonerado;

            lineas.Add(new
            {
                codigo = d.Codigo,
                unidad_medida = d.UnidadMedida,
                detalle = d.Opcion,
                cantidad = Formato(d.Cantidad),
                precio_unitario = Formato(d.Precio),
                subtotal = Formato(lineaSubtotal),
                descuento = Formato(lineaDescuento),
                impuesto = Formato(impuestoLinea),
                exonerado = Formato(exonerado)
            });
        }

        var ventaNeta = subtotalGeneral - descuentoGeneral;
        var impuestoNeto = impuestoGeneral - exoneradoGeneral;
        var total = ventaNeta + impuestoNeto;

        var datos = new
        {
            negocio = new
            {
                nombre_comercial = entidad?.NombreComercial,
                razon_social = entidad?.RazonSocial,
                identificacion = entidad?.Identificacion,
                codigo_pais = entidad?.CodigoPais,
                telefono = entidad?.Telefono,
                correo = entidad?.Correo,
                direccion_completa = $"{entidad?.Provincia}, {entidad?.Canton}, {entidad?.Distrito}, {entidad?.Direccion}",
                logo_data_uri = logoDataUri,
                fondo_data_uri = fondoDataUri,
                cuenta_leyenda = entidad?.CuentaLeyenda,
                cuenta_representante = entidad?.CuentaRepresentante,
                cuenta_corriente = entidad?.CuentaCorriente,
                cuenta_cliente = entidad?.CuentaCliente,
                cuenta_iban = entidad?.CuentaIban
            },
            cliente = new
            {
                identificacion = cliente?.Identificacion,
                nombre = cliente?.Nombre,
                telefono = cliente?.Telefono,
                correo = cliente?.Correo
            },
            documento = new
            {
                consecutivo = factura.Consecutivo,
                clave = factura.Clave,
                fecha = factura.Fecha,
                condicion_venta = factura.CondicionVenta,
                plazo_credito = PlazoCreditoVisible(factura.PlazoCredito),
                medio_pago = factura.MedioPago,
                moneda = factura.Moneda,
                moneda_valor = Formato(factura.MonedaValor),
                detalle = factura.Detalle
            },
            lineas,
            totales = new
            {
                subtotal = Formato(subtotalGeneral),
                descuento = Formato(descuentoGeneral),
                venta_neta = Formato(ventaNeta),
                impuesto = Formato(impuestoGeneral),
                exonerado = Formato(exoneradoGeneral),
                impuesto_neto = Formato(impuestoNeto),
                total = Formato(total),
                paga_con = Formato(factura.PagoCliente),
                vuelto = Formato(factura.VueltoCliente)
            },
            monto_en_letras = NumeroALetrasHelper.Convertir(total, MonedaTexto(factura.Moneda)),
            configuracion = new
            {
                version = configuracion?.VersionComprobante ?? "4.4",
                texto_autorizacion = configuracion?.TextoAutorizacion
            },
            pagina = 1
        };

        return await reportes.GenerarReporteAsync("Factura", datos, formato);
    }

    private static string Formato(decimal valor) => valor.ToString("N2", CultureInfo.InvariantCulture);

    private static string MonedaTexto(string? moneda) => (moneda ?? "Colones").ToUpperInvariant();

    // Contado guarda plazo_credito en "0" (string no vacío, truthy para Scriban), por eso
    // no basta con chequear null/"" en la plantilla -- solo se muestra si hay días reales.
    private static string? PlazoCreditoVisible(string? plazoCredito) =>
        int.TryParse(plazoCredito, out var dias) && dias > 0 ? plazoCredito : null;
}
