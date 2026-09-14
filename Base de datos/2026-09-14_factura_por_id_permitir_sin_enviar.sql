-- Base de datos: sw_procesos
-- Motivo: el botón "Ver PDF" en silex-app no hacía nada para una factura recién
-- registrada. Causa: ObtenerFacturaPorId usaba INNER JOIN contra
-- facturacionfacturahst (el historial de ENVÍO a Hacienda) -- una factura que
-- todavía no se ha enviado (Pendiente) no tiene fila ahí, así que el SP no
-- devolvía nada y el reporte de PDF (GenerarReporteAsync) daba 404. Mismo
-- patrón de bug que ya se corrigió en ObtenerNotasPorNegocio (ver
-- 2026-09-13_listado_documentos_monto_y_clave.sql).
--
-- Se cambia a LEFT JOIN: una factura pendiente de enviar ahora sí genera su
-- vista previa en PDF (sin Clave ni fecha de envío, que todavía no existen --
-- se usa f.fecha como respaldo), útil para revisarla antes de enviarla.
--
-- De paso se agrega "AND ff.Estado = 1": facturacionfacturahst puede tener
-- varias filas por factura (hasta 8 reales en la data del cliente, un intento
-- por cada reenvío) y el SP no filtraba la vigente -- mismo filtro que ya usa
-- ObtenerFacturasPorNegocio para esta misma tabla.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DELIMITER $$

DROP PROCEDURE IF EXISTS `ObtenerFacturaPorId`$$

CREATE PROCEDURE `ObtenerFacturaPorId`(`idFactura` INT)
BEGIN
    SELECT f.id_entidad IdEntidad, f.id_cliente IdCliente, tc.descripcion as 'TipoComprobante', cv.descripcion CondicionVenta,
        f.plazo_credito plazoCredito, m.descripcion Moneda, f.moneda_valor MonedaValor, mp.descripcion MedioPago,
        f.pago_cliente PagoCliente, f.vuelto_cliente VueltoCliente, f.detalle,
        ff.Clave, f.Consecutivo, DATE_FORMAT(IFNULL(ff.fecha, f.fecha), "%d/%m/%Y %h:%i:%s %p") fecha
    FROM `tbl_factura` f
    LEFT JOIN facturacionfacturahst ff ON f.id_factura = ff.IdFactura AND ff.Estado = 1
    INNER JOIN sw_hacienda.tipocomprobante tc ON f.id_tipo_comprobante = tc.id
    INNER JOIN sw_hacienda.condicionventa cv ON f.id_condicion_venta = cv.id
    INNER JOIN sw_hacienda.moneda m ON f.id_moneda = m.id
    INNER JOIN sw_hacienda.mediopago mp ON f.id_medio_pago = mp.id
        WHERE f.id_factura = idFactura;
END$$

DELIMITER ;
