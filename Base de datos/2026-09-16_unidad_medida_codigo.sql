-- Base de datos: sw_hacienda (usada por HaciendaCatalogService.Api, no por SilexCore
-- directamente -- vive en esta carpeta por la misma razón que
-- 2026-09-13_hacienda_tipo_documento_exoneracion_codigo.sql: es la única forma
-- de versionar cambios sobre esa base en este repo).
--
-- Motivo: "Agregar producto" en silex-app deja escribir la unidad de medida
-- como texto libre, aunque existe el catálogo real de Hacienda
-- (`unidadmedida`: m³, h, d, Uni, Otr). `ObtenerUnidadDeMedida` solo devolvía
-- `id`/`descripcion` -- para poder seguir llenando la columna heredada
-- `tbl_opcion_venta.unidad_medida` (VARCHAR corto, ver
-- 2026-09-16_producto_unidad_medida_catalogo.sql) con el código real y no solo
-- la descripción larga, hace falta también el `codigo`.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_hacienda < este_archivo.sql

DROP PROCEDURE IF EXISTS `ObtenerUnidadDeMedida`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerUnidadDeMedida`()
BEGIN
	SELECT u.`id`, u.`codigo`, u.`descripcion`
	FROM `unidadmedida` u
	WHERE u.estado = 1;
END$$

DELIMITER ;
