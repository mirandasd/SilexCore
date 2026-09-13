-- Base de datos: sw_hacienda (catálogo real de Hacienda, usado por HaciendaCatalogService.Api)
-- Motivo: el selector de "Tipo de exoneración" en silex-app solo soportaba 2
-- de los 12 tipos reales del catálogo de Hacienda (Compras Autorizadas /
-- Autorizado por Ley Especial, codificados a mano), así que al aplicar una
-- exoneración guardada de otro tipo (ej. "04 - Exenciones Dirección General
-- de Hacienda") se le forzaba el tipo equivocado. Además, al registrar una
-- exoneración manual nueva, tipoDocumentoCodigo se mandaba vacío -- Agregar
-- ExoneracionCompleta no podía resolver id_tipodocumento_exoneracion y
-- quedaba en NULL, perdiendo el tipo por completo.
--
-- ObtenerTipoDocumentoDeExoneracion devolvía `id` (numérico interno) en vez
-- de `codigo` (el valor de 2 dígitos que AgregarExoneracionCompleta necesita
-- para resolver el tipo vía `WHERE etd.codigo = tipoDocumentoCodigo`). Se
-- corrige para que el catálogo real sea utilizable end-to-end desde la app.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_hacienda < este_archivo.sql

DELIMITER $$

DROP PROCEDURE IF EXISTS `ObtenerTipoDocumentoDeExoneracion`$$

CREATE PROCEDURE `ObtenerTipoDocumentoDeExoneracion`()
BEGIN
	SELECT e.`codigo` Codigo, e.`descripcion` Descripcion
	FROM `exoneraciontipodocumento` e
	WHERE e.estado = 1
	ORDER BY e.codigo;
END$$

DELIMITER ;
