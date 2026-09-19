-- Base de datos: sw_procesos
-- Motivo: extiende a Recepción el mismo patrón de "archivar PDF + notificar" ya
-- construido para Factura (ver 2026-09-14_notificacion_cliente_factura.sql). A
-- diferencia de Factura/Nota, el destinatario sigue siendo el correo interno de
-- cuentas por pagar (NotificacionesSettings:CorreoCuentasPorPagar) -- lo que
-- cambia es el momento (después de que Hacienda confirma la recepción, no al
-- registrarla, como hacía el aviso de texto plano anterior) y el formato
-- (plantilla HTML + PDF/XML/Respuesta adjuntos, igual que Factura).
--
-- 1. Agrega FechaNotificacionCliente/CorreoNotificacion a
--    facturacionrecepcionhst (mismos nombres de columna que en
--    facturacionfacturahst/facturacionnotahst por consistencia de esquema,
--    aunque acá el destinatario es interno, no el emisor).
--
-- 2. Nuevo SP ObtenerHistoricoRecepcionPorId: junta tbl_recepcion_documento con
--    sw_cliente.cliente (nombre del emisor, informativo en el correo) y con
--    facturacionrecepcionhst.
--
-- 3. SP_ActualizarPdfHistoricoRecepcion / SP_MarcarNotificacionRecepcion:
--    updates puntuales sobre la fila de histórico activa, mismo criterio que
--    Factura/Nota.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

ALTER TABLE `facturacionrecepcionhst`
    ADD COLUMN IF NOT EXISTS `FechaNotificacionCliente` DATETIME NULL AFTER `EstadoHacienda`,
    ADD COLUMN IF NOT EXISTS `CorreoNotificacion` VARCHAR(255) NULL AFTER `FechaNotificacionCliente`;

DROP PROCEDURE IF EXISTS `ObtenerHistoricoRecepcionPorId`;
DROP PROCEDURE IF EXISTS `SP_ActualizarPdfHistoricoRecepcion`;
DROP PROCEDURE IF EXISTS `SP_MarcarNotificacionRecepcion`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerHistoricoRecepcionPorId`(IN `pIdRecepcionDocumento` INT)
BEGIN
    SELECT rd.`id_recepcion_documento` IdRecepcionDocumento, rd.`id_entidad` IdEntidad, rd.`id_cliente` IdCliente,
        c.`Nombre` NombreEmisor, rd.`clave_documento` ClaveDocumento, hst.`Consecutivo`,
        DATE_FORMAT(hst.`Fecha`, "%d/%m/%Y %h:%i:%s %p") Fecha,
        hst.`DocumentoXml`, hst.`DocumentoPdf`, hst.`DocumentoRespuesta`,
        hst.`EstadoEnvio`, hst.`EstadoHacienda`, hst.`FechaNotificacionCliente`, hst.`CorreoNotificacion`
    FROM `tbl_recepcion_documento` rd
    LEFT JOIN `sw_cliente`.`cliente` c ON rd.`id_cliente` = c.`IdCliente`
    LEFT JOIN `facturacionrecepcionhst` hst ON rd.`id_recepcion_documento` = hst.`IdRecepcion` AND hst.`Estado` = 1
    WHERE rd.`id_recepcion_documento` = pIdRecepcionDocumento;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `SP_ActualizarPdfHistoricoRecepcion`(IN `pIdRecepcionDocumento` INT, IN `PathDocumentoPdf` VARCHAR(250), OUT `msj` VARCHAR(100))
BEGIN
    UPDATE `facturacionrecepcionhst` hst
    SET hst.`DocumentoPdf` = PathDocumentoPdf
    WHERE hst.`IdRecepcion` = pIdRecepcionDocumento AND hst.`Estado` = 1;

    SET msj = 'Proceso completado';
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `SP_MarcarNotificacionRecepcion`(IN `pIdRecepcionDocumento` INT, IN `Destinatario` VARCHAR(255), OUT `msj` VARCHAR(100))
BEGIN
    UPDATE `facturacionrecepcionhst` hst
    SET hst.`FechaNotificacionCliente` = NOW(), hst.`CorreoNotificacion` = Destinatario
    WHERE hst.`IdRecepcion` = pIdRecepcionDocumento AND hst.`Estado` = 1;

    SET msj = 'Proceso completado';
END$$

DELIMITER ;
