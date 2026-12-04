-- Base de datos: sw_procesos
-- Motivo: caso real en producción (nota de crédito consecutivo
-- 00100001030000000185, "Anular documento de referencia" sobre la factura
-- 2910 por corrección de precio unitario) -- el XML ya enviado a Hacienda
-- tiene el detalle completo (SP_ObtenerDetalleServicioXml nunca filtró por
-- estado), pero el PDF de la nota y el monto en la lista de documentos
-- salían en ₡0.
--
-- Causa: AgregarNotaCredito, cuando idAccion=1 ("Anular documento de
-- referencia"), pone tbl_factura_detalle.estado=0 en la factura original
-- (2026-09-10_apilado_fix_fechas_y_anulacion.sql, correcto para el balance
-- de apilado). El PDF de la nota (NotaReporteService) reusaba
-- ObtenerDetallePorIdFactura -- la misma consulta de una factura en vivo,
-- que filtra fd.estado=1 -- así que en cuanto la nota anula la factura,
-- pierde acceso a su propio detalle. Lo mismo le pasaba al Monto de
-- ObtenerNotasPorNegocio/ObtenerNotasPorNegocioYMes (2026-10-27), que
-- también filtraba fd.estado=1 en su subconsulta.
--
-- Esto no es un caso aislado: pasa con TODA nota que anule una factura,
-- siempre en ₡0, tanto en PDF como en la lista.
--
-- Fix: una consulta de detalle separada para el reporte de notas
-- (ObtenerDetalleFacturaParaNotaPorId, idéntica a ObtenerDetallePorIdFactura
-- pero sin el filtro de estado) y se quita ese mismo filtro del Monto de
-- ObtenerNotasPorNegocio/YMes -- en los 3 casos, igual que ya hace
-- SP_ObtenerDetalleServicioXml: lo que la nota debe mostrar es lo que
-- realmente se facturó/acreditó, no si la factura sigue vigente o no. No
-- toca ObtenerDetallePorIdFactura ni el Monto de ObtenerFacturasPorNegocio
-- (esos sí deben reflejar el estado actual de una factura propia).
--
-- Aplicar con:
--   mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DROP PROCEDURE IF EXISTS `ObtenerDetalleFacturaParaNotaPorId`;
DROP PROCEDURE IF EXISTS `ObtenerNotasPorNegocio`;
DROP PROCEDURE IF EXISTS `ObtenerNotasPorNegocioYMes`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerDetalleFacturaParaNotaPorId`(`idFactura` INT)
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

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerNotasPorNegocio`(`IdEntidad` INT)
BEGIN
    SELECT n.`id_nota` id, f.`id_cliente` idCliente, c.`Nombre` NombreCliente, n.`tipo_nota` idTipoComprobante,
        DATE_FORMAT(n.fecha, "%d/%m/%Y %h:%i %p") fecha, n.Consecutivo, IFNULL(fn.EstadoEnvio, 0) EstadoEnvio,
        IF(fn.EstadoEnvio = 1, 'Enviado', 'Pendiente') Enviado, IFNULL(fn.EstadoHacienda, 0) EstadoHacienda,
        IF(fn.EstadoHacienda = 1, 'Aceptada', IF(fn.EstadoHacienda = 3, 'Rechazada', 'Pendiente')) Validacion,
        fn.DocumentoPdf, fn.DocumentoRespuesta, fn.Clave, fn.FechaNotificacionCliente,
        (SELECT SUM(fd.cantidad * fd.precio * (1 - fd.porcentaje_descuento / 100) * (1 + IF(fd.id_exoneracion > 0, 0, tt.valor / 100)))
         FROM `tbl_factura_detalle` fd
         INNER JOIN sw_hacienda.tipotarifa tt ON fd.id_tipo_tarifa = tt.id
         WHERE fd.id_factura = n.id_factura) Monto
    FROM `tbl_nota` n
    INNER JOIN tbl_factura f ON n.id_factura = f.id_factura
    LEFT JOIN sw_cliente.cliente c ON f.id_cliente = c.IdCliente
    LEFT JOIN facturacionnotahst fn ON n.id_nota = fn.IdNota AND fn.Estado = 1
    WHERE f.id_entidad = IdEntidad
    ORDER BY n.fecha DESC
    LIMIT 100;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerNotasPorNegocioYMes`(IN `IdEntidad` INT, IN `Anio` INT, IN `Mes` INT)
BEGIN
    SELECT n.`id_nota` id, f.`id_cliente` idCliente, c.`Nombre` NombreCliente, n.`tipo_nota` idTipoComprobante,
        DATE_FORMAT(n.fecha, "%d/%m/%Y %h:%i %p") fecha, n.Consecutivo, IFNULL(fn.EstadoEnvio, 0) EstadoEnvio,
        IF(fn.EstadoEnvio = 1, 'Enviado', 'Pendiente') Enviado, IFNULL(fn.EstadoHacienda, 0) EstadoHacienda,
        IF(fn.EstadoHacienda = 1, 'Aceptada', IF(fn.EstadoHacienda = 3, 'Rechazada', 'Pendiente')) Validacion,
        fn.DocumentoPdf, fn.DocumentoRespuesta, fn.Clave, fn.FechaNotificacionCliente,
        (SELECT SUM(fd.cantidad * fd.precio * (1 - fd.porcentaje_descuento / 100) * (1 + IF(fd.id_exoneracion > 0, 0, tt.valor / 100)))
         FROM `tbl_factura_detalle` fd
         INNER JOIN sw_hacienda.tipotarifa tt ON fd.id_tipo_tarifa = tt.id
         WHERE fd.id_factura = n.id_factura) Monto
    FROM `tbl_nota` n
    INNER JOIN tbl_factura f ON n.id_factura = f.id_factura
    LEFT JOIN sw_cliente.cliente c ON f.id_cliente = c.IdCliente
    LEFT JOIN facturacionnotahst fn ON n.id_nota = fn.IdNota AND fn.Estado = 1
    WHERE f.id_entidad = IdEntidad AND YEAR(n.fecha) = Anio AND MONTH(n.fecha) = Mes
    ORDER BY n.fecha DESC;
END$$

DELIMITER ;
