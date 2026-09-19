-- Base de datos: sw_procesos
-- Motivo: extiende a Nota el mismo patrón de "archivar PDF + notificar al
-- cliente" ya construido para Factura (ver 2026-09-14_notificacion_cliente_factura.sql):
--
-- 1. Agrega FechaNotificacionCliente/CorreoNotificacion a facturacionnotahst
--    (mismo criterio: la fila de histórico vive y muere con cada Clave).
--
-- 2. Nuevo SP ObtenerHistoricoNotaPorId: tbl_nota no tiene id_entidad/id_cliente
--    propios -- se heredan de tbl_factura (la factura que la nota referencia),
--    mismo criterio que usa ObtenerNotaPorId para el resto de sus datos.
--
-- 3. SP_ActualizarPdfHistoricoNota / SP_MarcarNotificacionNota: updates
--    puntuales sobre la fila de histórico activa, separados de
--    SP_AgregarHistoricoNota a propósito -- el PDF y la notificación ocurren
--    después de la respuesta de Hacienda, y no deben re-disparar la lógica de
--    código de seguridad de ese SP.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

ALTER TABLE `facturacionnotahst`
    ADD COLUMN IF NOT EXISTS `FechaNotificacionCliente` DATETIME NULL AFTER `EstadoHacienda`,
    ADD COLUMN IF NOT EXISTS `CorreoNotificacion` VARCHAR(255) NULL AFTER `FechaNotificacionCliente`;

DROP PROCEDURE IF EXISTS `ObtenerHistoricoNotaPorId`;
DROP PROCEDURE IF EXISTS `SP_ActualizarPdfHistoricoNota`;
DROP PROCEDURE IF EXISTS `SP_MarcarNotificacionNota`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerHistoricoNotaPorId`(IN `pIdNota` INT)
BEGIN
    SELECT n.`id_nota` IdNota, f.`id_entidad` IdEntidad, f.`id_cliente` IdCliente, n.`consecutivo` Consecutivo,
        hst.`Clave`, DATE_FORMAT(hst.`Fecha`, "%d/%m/%Y %h:%i:%s %p") Fecha,
        hst.`DocumentoXml`, hst.`DocumentoPdf`, hst.`DocumentoRespuesta`,
        hst.`EstadoEnvio`, hst.`EstadoHacienda`, hst.`FechaNotificacionCliente`, hst.`CorreoNotificacion`
    FROM `tbl_nota` n
    INNER JOIN `tbl_factura` f ON n.`id_factura` = f.`id_factura`
    LEFT JOIN `facturacionnotahst` hst ON n.`id_nota` = hst.`IdNota` AND hst.`Estado` = 1
    WHERE n.`id_nota` = pIdNota;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `SP_ActualizarPdfHistoricoNota`(IN `pIdNota` INT, IN `PathDocumentoPdf` VARCHAR(250), OUT `msj` VARCHAR(100))
BEGIN
    UPDATE `facturacionnotahst` hst
    SET hst.`DocumentoPdf` = PathDocumentoPdf
    WHERE hst.`IdNota` = pIdNota AND hst.`Estado` = 1;

    SET msj = 'Proceso completado';
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `SP_MarcarNotificacionNota`(IN `pIdNota` INT, IN `Destinatario` VARCHAR(255), OUT `msj` VARCHAR(100))
BEGIN
    UPDATE `facturacionnotahst` hst
    SET hst.`FechaNotificacionCliente` = NOW(), hst.`CorreoNotificacion` = Destinatario
    WHERE hst.`IdNota` = pIdNota AND hst.`Estado` = 1;

    SET msj = 'Proceso completado';
END$$

DELIMITER ;
