-- Base de datos: sw_procesos
-- Motivo: hallazgo de una segunda revision de QA. La notificacion al cliente ya
-- se guarda en facturacionnotahst/facturacionrecepcionhst (FechaNotificacionCliente,
-- ver 2026-09-17_notificacion_cliente_nota.sql y 2026-09-17_notificacion_recepcion.sql),
-- pero ObtenerNotasPorNegocio y ObtenerRecepcionPorNegocio no la devolvian -- la
-- lista de documentos nunca podia mostrar "notificado" para Nota ni Recepcion
-- (Factura ya la devuelve desde 2026-09-14_notificacion_cliente_factura.sql).
-- Solo se agrega la columna al SELECT; el resto de cada SP queda igual.
--
-- Aplicar con:
--   mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DROP PROCEDURE IF EXISTS `ObtenerNotasPorNegocio`;
DROP PROCEDURE IF EXISTS `ObtenerRecepcionPorNegocio`;

DELIMITER $$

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
         WHERE fd.id_factura = n.id_factura AND fd.estado = 1) Monto
    FROM `tbl_nota` n
    INNER JOIN tbl_factura f ON n.id_factura = f.id_factura
    LEFT JOIN sw_cliente.cliente c ON f.id_cliente = c.IdCliente
    LEFT JOIN facturacionnotahst fn ON n.id_nota = fn.IdNota AND fn.Estado = 1
    WHERE f.id_entidad = IdEntidad
    ORDER BY n.fecha DESC
    LIMIT 100;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerRecepcionPorNegocio`(IN `IdEntidad` INT)
BEGIN
    SELECT rd.`id_recepcion_documento` id, rd.`id_cliente` idCliente, c.`Nombre` NombreCliente,
        rd.`id_tipo_comprobante` idTipoComprobante, DATE_FORMAT(fr.fecha, "%d/%m/%Y %h:%i %p") fecha,
        fr.Consecutivo, fr.EstadoEnvio, IF(fr.EstadoEnvio = 1, 'Enviado', 'Pendiente') Enviado, fr.EstadoHacienda,
        IF(fr.EstadoHacienda = 1, 'Aceptada', IF(fr.EstadoHacienda = 3, 'Rechazada', 'Pendiente')) Validacion,
        fr.DocumentoPdf, fr.DocumentoRespuesta, NULL Clave, fr.FechaNotificacionCliente, rd.total Monto
    FROM `tbl_recepcion_documento` rd
    LEFT JOIN sw_cliente.cliente c ON rd.id_cliente = c.IdCliente
    LEFT JOIN facturacionrecepcionhst fr ON rd.id_recepcion_documento = fr.IdRecepcion AND fr.Estado = 1
    WHERE rd.`id_entidad` = IdEntidad
    ORDER BY rd.`id_recepcion_documento` DESC
    LIMIT 100;
END$$

DELIMITER ;
