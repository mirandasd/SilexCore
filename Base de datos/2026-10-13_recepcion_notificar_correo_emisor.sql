-- Base de datos: sw_procesos
-- Motivo: la notificación de Recepción se diseñó originalmente para ir a un
-- correo interno fijo de "cuentas por pagar" (NotificacionesSettings:CorreoCuentasPorPagar,
-- ver 2026-09-17_notificacion_recepcion.sql) -- en la práctica ese valor quedó
-- con el correo de pruebas puesto temporalmente para una prueba controlada y
-- nunca se revirtió, así que TODAS las notificaciones de Recepción de
-- producción real llegaron a ese correo de pruebas en vez del destinatario
-- correcto.
--
-- Decisión del usuario: en vez de depender de un valor de configuración
-- manual (que ya demostró ser frágil), Recepción ahora notifica al correo
-- real del PROVEEDOR (emisor del documento), guardado en sw_cliente -- mismo
-- patrón que ya usan Factura y Nota con su cliente. `ObtenerHistoricoRecepcionPorId`
-- ya traía el nombre del emisor (`c.Nombre`); se agrega también `c.Correo`.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql
-- Requiere redesplegar SilexCore-Api (HistoricoRecepcionDto/RecepcionNotificacionService).

DROP PROCEDURE IF EXISTS `ObtenerHistoricoRecepcionPorId`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerHistoricoRecepcionPorId`(IN `pIdRecepcionDocumento` INT)
BEGIN
    SELECT rd.`id_recepcion_documento` IdRecepcionDocumento, rd.`id_entidad` IdEntidad, rd.`id_cliente` IdCliente,
        c.`Nombre` NombreEmisor, c.`Correo` CorreoEmisor, rd.`clave_documento` ClaveDocumento, hst.`Consecutivo`,
        DATE_FORMAT(hst.`Fecha`, "%d/%m/%Y %h:%i:%s %p") Fecha,
        hst.`DocumentoXml`, hst.`DocumentoPdf`, hst.`DocumentoRespuesta`,
        hst.`EstadoEnvio`, hst.`EstadoHacienda`, hst.`FechaNotificacionCliente`, hst.`CorreoNotificacion`
    FROM `tbl_recepcion_documento` rd
    LEFT JOIN `sw_cliente`.`cliente` c ON rd.`id_cliente` = c.`IdCliente`
    LEFT JOIN `facturacionrecepcionhst` hst ON rd.`id_recepcion_documento` = hst.`IdRecepcion` AND hst.`Estado` = 1
    WHERE rd.`id_recepcion_documento` = pIdRecepcionDocumento;
END$$

DELIMITER ;
