-- Base de datos: sw_procesos
-- Motivo: mismo bug que 2026-10-29_nota_detalle_y_monto_sin_filtrar_anulada.sql,
-- pero del lado de la factura: la factura 2910 (anulada por la nota 219, ver
-- el script anterior) también sale en ₡0 en su propio PDF y en el monto de
-- la lista de facturas (consecutivo 00100001010000002161), aunque el XML que
-- ya se envió a Hacienda sí tiene el detalle real completo.
--
-- Causa idéntica: `ObtenerDetallePorIdFactura` (usada por FacturaReporteService
-- para el PDF) y el `Monto` de `ObtenerFacturasPorNegocio`/
-- `ObtenerFacturasPorNegocioYMes` filtran `fd.estado = 1` -- correcto mientras
-- la factura está vigente, pero en cuanto una nota la anula ("Anular documento
-- de referencia"), `AgregarNotaCredito` pone ese estado en 0 en TODAS sus
-- líneas (2026-09-10_apilado_fix_fechas_y_anulacion.sql, para el balance de
-- apilado) -- y la factura pierde acceso a su propio detalle, igual que le
-- pasaba a la nota.
--
-- Revisado: en todo el código, `tbl_factura_detalle.estado` SOLO se pone en 0
-- desde esa anulación -- no existe ningún otro camino (editar/reemplazar una
-- línea individual) que lo haga. Así que filtrar por `fd.estado=1` en estos 2
-- lugares nunca sirvió para otra cosa más que ocultar el detalle de una
-- factura anulada -- se quita el filtro por completo, igual que ya se hizo
-- para la nota: lo que se muestra debe coincidir con lo que realmente se
-- facturó/envió a Hacienda, esté o no la factura vigente.
--
-- No toca ObtenerDetalleFacturaParaNotaPorId (ya sin ese filtro desde ayer) ni
-- el Monto de ObtenerNotasPorNegocio/YMes (idem). ObtenerFacturaPorConsecutivoParaNota
-- tampoco se toca: ya filtra `f.estado = 1` en el WHERE, así que una factura
-- anulada ni siquiera aparece ahí como candidata para otra nota.
--
-- Aplicar con:
--   mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DROP PROCEDURE IF EXISTS `ObtenerDetallePorIdFactura`;
DROP PROCEDURE IF EXISTS `ObtenerFacturasPorNegocio`;
DROP PROCEDURE IF EXISTS `ObtenerFacturasPorNegocioYMes`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerDetallePorIdFactura`(`idFactura` INT)
BEGIN
	SELECT fd.`id_exoneracion` IdExoneracion, ov.codigo, ov.opcion, cp.`descripcion` codigoProducto, um.`descripcion` UnidadMedida, fd.`medida_comercial` MedidaComercial, fd.`codigo_cabys` CodigoCabys, fd.`cantidad`, fd.`precio`, fd.`detalle`, fd.`porcentaje_descuento` PorcentajeDescuento, fd.`naturaleza_descuento` NaturalezaDescuento, ti.descripcion TipoImpuesto, tt.`descripcion` TipoTarifa, tt.valor ValorTarifa, e.porcentaje PorcentajeExoneracion
	FROM `tbl_factura_detalle` fd
	INNER JOIN sw_administracion.tbl_opcion_venta ov ON fd.id_opcion_venta = ov.id_opcion_venta
	INNER JOIN sw_hacienda.codigoproducto cp ON fd.`id_codigo_producto` = cp.id
	INNER JOIN sw_hacienda.unidadmedida um ON fd.`id_unidad_medida` = um.id
	INNER JOIN sw_hacienda.tipoimpuesto ti ON fd.`id_tipo_impuesto` = ti.id
	INNER JOIN sw_hacienda.tipotarifa tt ON fd.`id_tipo_tarifa` = tt.id
	LEFT JOIN `tbl_exoneracion` e ON fd.id_exoneracion = e.id_exoneracion
	WHERE fd.id_factura = idFactura;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerFacturasPorNegocio`(IN `IdEntidad` INT)
BEGIN
    SELECT f.`id_factura` id, f.`id_cliente` idCliente, c.`Nombre` NombreCliente, f.`id_tipo_comprobante` idTipoComprobante,
        DATE_FORMAT(f.fecha, "%d/%m/%Y %h:%i %p") fecha, f.Consecutivo, IFNULL(ff.EstadoEnvio, 0) EstadoEnvio,
        IF(ff.EstadoEnvio = 1, 'Enviado', 'Pendiente') Enviado, IFNULL(ff.EstadoHacienda, 0) EstadoHacienda,
        IF(ff.EstadoHacienda = 1, 'Aceptada', IF(ff.EstadoHacienda = 3, 'Rechazada', 'Pendiente')) Validacion,
        ff.DocumentoPdf, ff.DocumentoRespuesta, ff.Clave, ff.FechaNotificacionCliente,
        (SELECT SUM(fd.cantidad * fd.precio * (1 - fd.porcentaje_descuento / 100) * (1 + IF(fd.id_exoneracion > 0, 0, tt.valor / 100)))
         FROM `tbl_factura_detalle` fd
         INNER JOIN sw_hacienda.tipotarifa tt ON fd.id_tipo_tarifa = tt.id
         WHERE fd.id_factura = f.id_factura) Monto
    FROM `tbl_factura` f
    LEFT JOIN sw_cliente.cliente c ON f.id_cliente = c.IdCliente
    LEFT JOIN facturacionfacturahst ff ON f.id_factura = ff.IdFactura AND ff.Estado = 1
    WHERE f.`id_entidad` = IdEntidad
    ORDER BY f.Fecha DESC
    LIMIT 100;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerFacturasPorNegocioYMes`(IN `IdEntidad` INT, IN `Anio` INT, IN `Mes` INT)
BEGIN
    SELECT f.`id_factura` id, f.`id_cliente` idCliente, c.`Nombre` NombreCliente, f.`id_tipo_comprobante` idTipoComprobante,
        DATE_FORMAT(f.fecha, "%d/%m/%Y %h:%i %p") fecha, f.Consecutivo, IFNULL(ff.EstadoEnvio, 0) EstadoEnvio,
        IF(ff.EstadoEnvio = 1, 'Enviado', 'Pendiente') Enviado, IFNULL(ff.EstadoHacienda, 0) EstadoHacienda,
        IF(ff.EstadoHacienda = 1, 'Aceptada', IF(ff.EstadoHacienda = 3, 'Rechazada', 'Pendiente')) Validacion,
        ff.DocumentoPdf, ff.DocumentoRespuesta, ff.Clave,
        (SELECT SUM(fd.cantidad * fd.precio * (1 - fd.porcentaje_descuento / 100) * (1 + IF(fd.id_exoneracion > 0, 0, tt.valor / 100)))
         FROM `tbl_factura_detalle` fd
         INNER JOIN sw_hacienda.tipotarifa tt ON fd.id_tipo_tarifa = tt.id
         WHERE fd.id_factura = f.id_factura) Monto
    FROM `tbl_factura` f
    LEFT JOIN sw_cliente.cliente c ON f.id_cliente = c.IdCliente
    LEFT JOIN facturacionfacturahst ff ON f.id_factura = ff.IdFactura AND ff.Estado = 1
    WHERE f.`id_entidad` = IdEntidad AND YEAR(f.fecha) = Anio AND MONTH(f.fecha) = Mes
    ORDER BY f.Fecha DESC;
END$$

DELIMITER ;
