-- Base de datos: sw_procesos
-- Motivo: desde el fix de hoy (SP_ObtenerFacturaXml regenera Clave en TODO
-- envío real, no solo en reintentos -- ver 2026-10-14_factura_consecutivo_nuevo_en_reintento.sql),
-- `SP_AgregarHistoricoFactura` quedó desactualizado: en la rama de "primer
-- envío normal" (factura Pendiente, CodigoSeguridad > 0 pero EstadoEnvio
-- previo = 0) el UPDATE solo tocaba Fecha/Documentos/Estados -- nunca la
-- columna `Clave`, porque ANTES de hoy la Clave de un primer envío siempre
-- era la misma que ya estaba guardada desde el registro.
--
-- Efecto real confirmado en producción (facturas 2170/2171): el envío
-- genuino SÍ usó una Clave nueva y Hacienda la recibió bien (200 inmediato),
-- pero la base se quedó con la Clave VIEJA -- "Validar" seguía preguntándole
-- a Hacienda por un documento que nunca se envió, quedando atascado en
-- "procesando" para siempre (en realidad "no ha sido recibido", mostrado
-- como procesando por el fix de hace unos días que suaviza ese caso).
--
-- Fix: la rama de "primer envío" también actualiza Clave. Se usa una
-- variable local (`claveNueva`) en vez del parámetro `Clave` directo en el
-- UPDATE -- en un procedimiento, si el nombre de un parámetro coincide con
-- el de una columna referenciada en la MISMA sentencia UPDATE, MySQL
-- resuelve a favor de la columna ("SET Clave = Clave" sería un no-op
-- silencioso), mismo problema ya encontrado y corregido ayer para el
-- consecutivo de Recepción.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql
-- Aplicar DESPUÉS de 2026-10-14_factura_consecutivo_nuevo_en_reintento.sql.

DELIMITER $$

DROP PROCEDURE IF EXISTS `SP_AgregarHistoricoFactura`$$

CREATE PROCEDURE `SP_AgregarHistoricoFactura`(IN `idDocumento` INT, IN `Fecha` DATETIME, IN `Clave` VARCHAR(50), IN `PathDocumentoXml` VARCHAR(250), IN `PathDocumentoPdf` VARCHAR(250), IN `PathDocumentoRespuesta` VARCHAR(250), IN `EstadoEnvio` INT, IN `EstadoHacienda` INT, OUT `msj` VARCHAR(100))
BEGIN
	DECLARE CodigoSeguridad INT DEFAULT 0;
	DECLARE estadoEnvioPrevio INT DEFAULT 0;
	DECLARE claveNueva VARCHAR(50) DEFAULT Clave;

	SELECT ff.`CodigoSeguridad`, ff.`EstadoEnvio`
	INTO CodigoSeguridad, estadoEnvioPrevio
	FROM `facturacionfacturahst` ff
	WHERE ff.IdFactura = idDocumento AND ff.Estado = 1;

	IF CodigoSeguridad > 0 AND estadoEnvioPrevio = 1 THEN
		SET CodigoSeguridad = CodigoSeguridad + 1;
		UPDATE `facturacionfacturahst` ff
		SET `Estado` = 0
		WHERE ff.IdFactura = idDocumento AND ff.Estado = 1;

		INSERT INTO `facturacionfacturahst`(`IdFactura`, `Fecha`, `Clave`, `DocumentoXml`, `DocumentoPdf`, `DocumentoRespuesta`, `EstadoEnvio`, `EstadoHacienda`, `CodigoSeguridad`)
		VALUES (idDocumento, Fecha, claveNueva, PathDocumentoXml, PathDocumentoPdf, PathDocumentoRespuesta, EstadoEnvio, EstadoHacienda, CodigoSeguridad);
	ELSEIF CodigoSeguridad > 0 THEN
		-- Antes no tocaba `Clave` acá -- asumía que un primer envío siempre
		-- reusaba la misma Clave de registro. Ya no es cierto desde hoy
		-- (SP_ObtenerFacturaXml la regenera en todo envío real), así que se
		-- guarda la Clave realmente enviada/aceptada por Hacienda.
		UPDATE `facturacionfacturahst` ff
		SET `Fecha` = Fecha, `Clave` = claveNueva, `DocumentoXml` = PathDocumentoXml, `DocumentoPdf` = PathDocumentoPdf,
			`DocumentoRespuesta` = PathDocumentoRespuesta, `EstadoEnvio` = EstadoEnvio, `EstadoHacienda` = EstadoHacienda
		WHERE ff.IdFactura = idDocumento AND ff.Estado = 1;
	ELSE
		SET CodigoSeguridad = 1;
		INSERT INTO `facturacionfacturahst`(`IdFactura`, `Fecha`, `Clave`, `DocumentoXml`, `DocumentoPdf`, `DocumentoRespuesta`, `EstadoEnvio`, `EstadoHacienda`, `CodigoSeguridad`)
		VALUES (idDocumento, Fecha, claveNueva, PathDocumentoXml, PathDocumentoPdf, PathDocumentoRespuesta, EstadoEnvio, EstadoHacienda, CodigoSeguridad);
	END IF;

	SET msj = 'Proceso completado';
END$$

DELIMITER ;
