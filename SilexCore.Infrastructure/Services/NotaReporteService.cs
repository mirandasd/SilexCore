using System.Globalization;
using SilexCore.Domain.Interfaces.Infraestructura.Persistence;
using SilexCore.Domain.Interfaces.Infraestructura.Services;

namespace SilexCore.Infrastructure.Services;

// Arma los datos de la representación gráfica (PDF/HTML) de una nota de
// crédito y la manda a generar vía ReportingService (plantilla "Nota").
// tbl_nota no trae cliente/receptor/detalle de líneas propios -- se heredan
// de la factura referenciada (mismo criterio que SP_ObtenerNotaXml usa para
// armar el XML real), por eso se reusan IFacturaRepository/IClienteRepository
// tal cual los usa FacturaReporteService.
public class NotaReporteService(
    INotaRepository notaRepo,
    IFacturaRepository facturaRepo,
    IClienteRepository clienteRepo,
    IUsuarioRepository usuarioRepo,
    IImagenReporteService imagenes,
    IReporteService reportes) : INotaReporteService
{
    public async Task<(byte[] Contenido, string ContentType)?> GenerarReporteAsync(int idNota, string formato = "pdf")
    {
        var nota = await notaRepo.ObtenerNotaPorIdAsync(idNota);
        if (nota is null) return null;

        // No usa ObtenerDetalleFacturaPorIdAsync (filtra estado=1): una nota que anula
        // la factura referenciada pone ese estado en 0, y esta consulta debe seguir
        // mostrando lo que realmente se facturó/acreditó, igual que ya hace el XML.
        var detalle = await facturaRepo.ObtenerDetalleFacturaParaNotaPorIdAsync(nota.IdFactura);
        var cliente = await clienteRepo.ObtenerClientePorIdAsync(nota.IdCliente);
        var entidad = await usuarioRepo.ObtenerEntidadReporteAsync(nota.IdEntidad);
        var configuracion = await usuarioRepo.ObtenerConfiguracionDocumentoAsync();

        var logoDataUri = await imagenes.ObtenerComoDataUriAsync(entidad?.LogoArchivo);
        var fondoDataUri = await imagenes.ObtenerComoDataUriAsync(entidad?.FondoArchivo);

        var lineas = new List<object>();
        decimal subtotalGeneral = 0, descuentoGeneral = 0, impuestoGeneral = 0, exoneradoGeneral = 0;

        // Mismo cálculo que FacturaReporteService: se muestra el impuesto
        // completo (antes de exonerar) y el monto exonerado por separado, para
        // que el cliente vea las tres cifras (impuesto, exonerado, neto) en vez
        // de "Gravado"/"Impuesto Neto" repitiendo el mismo valor.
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
                consecutivo = nota.Consecutivo,
                clave = nota.Clave,
                fecha = nota.Fecha,
                condicion_venta = nota.CondicionVenta,
                plazo_credito = PlazoCreditoVisible(nota.PlazoCredito),
                medio_pago = nota.MedioPago,
                moneda = nota.Moneda,
                moneda_valor = Formato(nota.MonedaValor),
                detalle = nota.Razon,
                accion = nota.Accion,
                razon = nota.Razon,
                referencia_consecutivo = nota.FacturaConsecutivo,
                referencia_clave = nota.FacturaClave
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
                total = Formato(total)
            },
            monto_en_letras = NumeroALetrasHelper.Convertir(total, MonedaTexto(nota.Moneda)),
            configuracion = new
            {
                version = configuracion?.VersionComprobante ?? "4.4",
                texto_autorizacion = configuracion?.TextoAutorizacion
            },
            pagina = 1
        };

        return await reportes.GenerarReporteAsync("Nota", datos, formato);
    }

    private static string Formato(decimal valor) => valor.ToString("N2", CultureInfo.InvariantCulture);

    private static string MonedaTexto(string? moneda) => (moneda ?? "Colones").ToUpperInvariant();

    // Contado guarda plazo_credito en "0" (string no vacío, truthy para Scriban), por eso
    // no basta con chequear null/"" en la plantilla -- solo se muestra si hay días reales.
    private static string? PlazoCreditoVisible(string? plazoCredito) =>
        int.TryParse(plazoCredito, out var dias) && dias > 0 ? plazoCredito : null;
}
