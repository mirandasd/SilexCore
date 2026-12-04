-- Base de datos: sw_procesos
-- Motivo: una encargada buscaba una factura de 2025 de la que solo tenía
-- cliente y monto -- no la encontró en la pantalla y terminó revisando
-- carpeta por carpeta en el disco mes a mes hasta dar con el PDF.
-- ObtenerFacturasPorNegocio/ObtenerNotasPorNegocio/ObtenerRecepcionPorNegocio
-- (ver 2026-09-14_notificacion_cliente_factura.sql y
-- 2026-09-18_notificacion_lista_nota_recepcion.sql) solo traen los últimos
-- 100 documentos por negocio -- correcto para la vista normal (rápida, sin
-- filtros), pero cualquier documento fuera de esa ventana queda invisible
-- para el buscador de la pantalla, que solo filtra sobre lo ya cargado.
--
-- Se agregan 3 SPs nuevos para consulta histórica por mes/año (mismo SELECT
-- que cada uno de los 3 ya existentes, sin tocarlos), para que la pantalla
-- ofrezca un selector "Histórico: mes/año" sin limitar a 100 filas -- un mes
-- real de documentos nunca es tan grande como para necesitar ese límite.
--
-- Aplicar con:
--   mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DROP PROCEDURE IF EXISTS `ObtenerFacturasPorNegocioYMes`;
DROP PROCEDURE IF EXISTS `ObtenerNotasPorNegocioYMes`;
DROP PROCEDURE IF EXISTS `ObtenerRecepcionPorNegocioYMes`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerFacturasPorNegocioYMes`(IN `IdEntidad` INT, IN `Anio` INT, IN `Mes` INT)
BEGIN
    SELECT f.`id_factura` id, f.`id_cliente` idCliente, c.`Nombre` NombreCliente, f.`id_tipo_comprobante` idTipoComprobante,
        DATE_FORMAT(f.fecha, "%d/%m/%Y %h:%i %p") fecha, f.Consecutivo, IFNULL(ff.EstadoEnvio, 0) EstadoEnvio,
        IF(ff.EstadoEnvio = 1, 'Enviado', 'Pendiente') Enviado, IFNULL(ff.EstadoHacienda, 0) EstadoHacienda,
        IF(ff.EstadoHacienda = 1, 'Aceptada', IF(ff.EstadoHacienda = 3, 'Rechazada', 'Pendiente')) Validacion,
        ff.DocumentoPdf, ff.DocumentoRespuesta, ff.Clave, ff.FechaNotificacionCliente,
        (SELECT SUM(fd.cantidad * fd.precio * (1 - fd.porcentaje_descuento / 100) * (1 + IF(fd.id_exoneracion > 0, 0, tt.valor / 100)))
         FROM `tbl_factura_detalle` fd
         INNER JOIN sw_hacienda.tipotarifa tt ON fd.id_tipo_tarifa = tt.id
         WHERE fd.id_factura = f.id_factura AND fd.estado = 1) Monto
    FROM `tbl_factura` f
    LEFT JOIN sw_cliente.cliente c ON f.id_cliente = c.IdCliente
    LEFT JOIN facturacionfacturahst ff ON f.id_factura = ff.IdFactura AND ff.Estado = 1
    WHERE f.`id_entidad` = IdEntidad AND YEAR(f.fecha) = Anio AND MONTH(f.fecha) = Mes
    ORDER BY f.Fecha DESC;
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
         WHERE fd.id_factura = n.id_factura AND fd.estado = 1) Monto
    FROM `tbl_nota` n
    INNER JOIN tbl_factura f ON n.id_factura = f.id_factura
    LEFT JOIN sw_cliente.cliente c ON f.id_cliente = c.IdCliente
    LEFT JOIN facturacionnotahst fn ON n.id_nota = fn.IdNota AND fn.Estado = 1
    WHERE f.id_entidad = IdEntidad AND YEAR(n.fecha) = Anio AND MONTH(n.fecha) = Mes
    ORDER BY n.fecha DESC;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerRecepcionPorNegocioYMes`(IN `IdEntidad` INT, IN `Anio` INT, IN `Mes` INT)
BEGIN
    SELECT rd.`id_recepcion_documento` id, rd.`id_cliente` idCliente, c.`Nombre` NombreCliente,
        rd.`id_tipo_comprobante` idTipoComprobante, DATE_FORMAT(fr.fecha, "%d/%m/%Y %h:%i %p") fecha,
        fr.Consecutivo, fr.EstadoEnvio, IF(fr.EstadoEnvio = 1, 'Enviado', 'Pendiente') Enviado, fr.EstadoHacienda,
        IF(fr.EstadoHacienda = 1, 'Aceptada', IF(fr.EstadoHacienda = 3, 'Rechazada', 'Pendiente')) Validacion,
        fr.DocumentoPdf, fr.DocumentoRespuesta, NULL Clave, fr.FechaNotificacionCliente, rd.total Monto
    FROM `tbl_recepcion_documento` rd
    LEFT JOIN sw_cliente.cliente c ON rd.id_cliente = c.IdCliente
    LEFT JOIN facturacionrecepcionhst fr ON rd.id_recepcion_documento = fr.IdRecepcion AND fr.Estado = 1
    WHERE rd.`id_entidad` = IdEntidad AND YEAR(fr.fecha) = Anio AND MONTH(fr.fecha) = Mes
    ORDER BY rd.`id_recepcion_documento` DESC;
END$$

DELIMITER ;
