-- Base de datos: sw_procesos
-- Motivo: hallazgo de una segunda revision de QA. Un documento ya enviado a
-- Hacienda pero todavia "procesando" (EstadoEnvio=1, EstadoHacienda=2) solo podia
-- resolverse reenviandolo, y reenviar acuna una Clave/consecutivo nuevo
-- (SP_AgregarHistorico* crea otra fila con CodigoSeguridad+1 cuando ya hubo un
-- envio) -- si el primer envio terminaba aceptado, Hacienda quedaba con dos
-- comprobantes para el mismo documento.
--
-- Estos SP permiten refrescar el estado del historico ACTIVO en sitio (sin crear
-- fila nueva ni tocar CodigoSeguridad/Clave) cuando se consulta a Hacienda en vez
-- de reenviar. Solo actualiza filas ya enviadas (EstadoEnvio = 1). Si la consulta
-- trajo el XML de respuesta, se guarda su ruta; si no, se conserva la que hubiera.
--
-- Aplicar con:
--   mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DROP PROCEDURE IF EXISTS `SP_ActualizarEstadoHaciendaHistoricoFactura`;
DROP PROCEDURE IF EXISTS `SP_ActualizarEstadoHaciendaHistoricoNota`;
DROP PROCEDURE IF EXISTS `SP_ActualizarEstadoHaciendaHistoricoRecepcion`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `SP_ActualizarEstadoHaciendaHistoricoFactura`(IN `pIdFactura` INT, IN `pEstadoHacienda` INT, IN `pPathRespuesta` VARCHAR(250), OUT `msj` VARCHAR(100))
BEGIN
    UPDATE `facturacionfacturahst` hst
    SET hst.`EstadoHacienda` = pEstadoHacienda,
        hst.`DocumentoRespuesta` = IFNULL(NULLIF(pPathRespuesta, ''), hst.`DocumentoRespuesta`)
    WHERE hst.`IdFactura` = pIdFactura AND hst.`Estado` = 1 AND hst.`EstadoEnvio` = 1;

    SET msj = 'Proceso completado';
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `SP_ActualizarEstadoHaciendaHistoricoNota`(IN `pIdNota` INT, IN `pEstadoHacienda` INT, IN `pPathRespuesta` VARCHAR(250), OUT `msj` VARCHAR(100))
BEGIN
    UPDATE `facturacionnotahst` hst
    SET hst.`EstadoHacienda` = pEstadoHacienda,
        hst.`DocumentoRespuesta` = IFNULL(NULLIF(pPathRespuesta, ''), hst.`DocumentoRespuesta`)
    WHERE hst.`IdNota` = pIdNota AND hst.`Estado` = 1 AND hst.`EstadoEnvio` = 1;

    SET msj = 'Proceso completado';
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `SP_ActualizarEstadoHaciendaHistoricoRecepcion`(IN `pIdRecepcionDocumento` INT, IN `pEstadoHacienda` INT, IN `pPathRespuesta` VARCHAR(250), OUT `msj` VARCHAR(100))
BEGIN
    UPDATE `facturacionrecepcionhst` hst
    SET hst.`EstadoHacienda` = pEstadoHacienda,
        hst.`DocumentoRespuesta` = IFNULL(NULLIF(pPathRespuesta, ''), hst.`DocumentoRespuesta`)
    WHERE hst.`IdRecepcion` = pIdRecepcionDocumento AND hst.`Estado` = 1 AND hst.`EstadoEnvio` = 1;

    SET msj = 'Proceso completado';
END$$

DELIMITER ;
