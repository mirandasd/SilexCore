-- Base de datos: sw_procesos
-- Motivo: el PDF de la factura mostraba "Impuesto Neto: 0.00" para CUALQUIER
-- línea con exoneración aplicada, sin importar el porcentaje real. Causa:
-- FacturaReporteService.cs mueve el 100% del impuesto de la línea a
-- "Exonerado" en cuanto id_exoneracion > 0 (comentario en el propio código:
-- "no se prorratea por porcentaje de exoneración -- ObtenerDetallePorIdFactura
-- no lo trae hoy"). Con una exoneración real del 13% (no 100%), el reporte
-- reportaría ₡0 de impuesto neto cuando en realidad se debe el 87% restante --
-- un problema serio de subreporte fiscal en el documento oficial.
--
-- Se agrega el LEFT JOIN a tbl_exoneracion para traer el porcentaje real, así
-- FacturaReporteService puede prorratear correctamente (fix de código aparte).
--
-- CORRECCION (2026-09-18): el razonamiento de arriba ("13% de exoneracion = queda el 87% del
-- impuesto") era erroneo. El porcentaje de tbl_exoneracion son PUNTOS DE TARIFA de IVA
-- (0, 1, 2, 4, 8, 13): 13 sobre una linea al 13% exonera TODO el impuesto. El monto exonerado es
-- base x porcentaje / 100, igual que MontoExoneracion en SP_ObtenerDetalleServicioXml (lo que
-- se manda a Hacienda). Este script (traer el porcentaje real) sigue siendo correcto; lo que
-- se corrigio fue la formula en FacturaReporteService/NotaReporteService (antes impuesto x %).
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DELIMITER $$

DROP PROCEDURE IF EXISTS `ObtenerDetallePorIdFactura`$$

CREATE PROCEDURE `ObtenerDetallePorIdFactura`(`idFactura` INT)
BEGIN
	SELECT fd.`id_exoneracion` IdExoneracion, ov.codigo, ov.opcion, cp.`descripcion` codigoProducto, um.`descripcion` UnidadMedida, fd.`medida_comercial` MedidaComercial, fd.`codigo_cabys` CodigoCabys, fd.`cantidad`, fd.`precio`, fd.`detalle`, fd.`porcentaje_descuento` PorcentajeDescuento, fd.`naturaleza_descuento` NaturalezaDescuento, ti.descripcion TipoImpuesto, tt.`descripcion` TipoTarifa, tt.valor ValorTarifa, e.porcentaje PorcentajeExoneracion
	FROM `tbl_factura_detalle` fd
	INNER JOIN sw_administracion.tbl_opcion_venta ov ON fd.id_opcion_venta = ov.id_opcion_venta
	INNER JOIN sw_hacienda.codigoproducto cp ON fd.`id_codigo_producto` = cp.id
	INNER JOIN sw_hacienda.unidadmedida um ON fd.`id_unidad_medida` = um.id
	INNER JOIN sw_hacienda.tipoimpuesto ti ON fd.`id_tipo_impuesto` = ti.id
	INNER JOIN sw_hacienda.tipotarifa tt ON fd.`id_tipo_tarifa` = tt.id
	LEFT JOIN `tbl_exoneracion` e ON fd.id_exoneracion = e.id_exoneracion
	WHERE fd.`estado` = 1 AND fd.id_factura = idFactura;
END$$

DELIMITER ;
