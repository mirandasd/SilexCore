-- La lista de Facturas/Notas/Recepción en silex-app todavía usaba datos
-- mockeados (mockDocuments.ts) porque ObtenerFacturasPorNegocio/
-- ObtenerNotasPorNegocio/ObtenerRecepcionPorNegocio no traían el monto de
-- cada documento (no había forma de calcularlo en el frontend) ni la Clave
-- de Hacienda (para el modal de respuesta). Se agrega ambos.
--
-- De paso se corrige un bug real en ObtenerNotasPorNegocio: usaba
-- INNER JOIN contra facturacionnotahst, así que una nota recién registrada
-- que todavía no se ha enviado a Hacienda (sin fila en el histórico) quedaba
-- completamente fuera de la lista. Factura y Recepción ya usaban LEFT JOIN
-- correctamente; Nota se alinea al mismo patrón (y de paso usa n.fecha en
-- vez de fn.fecha para poder ordenar/mostrar la fecha aunque no exista
-- histórico todavía).

DROP PROCEDURE IF EXISTS `ObtenerFacturasPorNegocio`;
DROP PROCEDURE IF EXISTS `ObtenerNotasPorNegocio`;
DROP PROCEDURE IF EXISTS `ObtenerRecepcionPorNegocio`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerFacturasPorNegocio`(IN `IdEntidad` INT)
BEGIN
    SELECT f.`id_factura` id, f.`id_cliente` idCliente, c.`Nombre` NombreCliente, f.`id_tipo_comprobante` idTipoComprobante,
        DATE_FORMAT(f.fecha, "%d/%m/%Y %h:%i %p") fecha, f.Consecutivo, IFNULL(ff.EstadoEnvio, 0) EstadoEnvio,
        IF(ff.EstadoEnvio = 1, 'Enviado', 'Pendiente') Enviado, IFNULL(ff.EstadoHacienda, 0) EstadoHacienda,
        IF(ff.EstadoHacienda = 1, 'Aceptada', IF(ff.EstadoHacienda = 3, 'Rechazada', 'Pendiente')) Validacion,
        ff.DocumentoPdf, ff.DocumentoRespuesta, ff.Clave,
        (SELECT SUM(fd.cantidad * fd.precio * (1 - fd.porcentaje_descuento / 100) * (1 + IF(fd.id_exoneracion > 0, 0, tt.valor / 100)))
         FROM `tbl_factura_detalle` fd
         INNER JOIN sw_hacienda.tipotarifa tt ON fd.id_tipo_tarifa = tt.id
         WHERE fd.id_factura = f.id_factura AND fd.estado = 1) Monto
    FROM `tbl_factura` f
    LEFT JOIN sw_cliente.cliente c ON f.id_cliente = c.IdCliente
    LEFT JOIN facturacionfacturahst ff ON f.id_factura = ff.IdFactura AND ff.Estado = 1
    WHERE f.`id_entidad` = IdEntidad
    ORDER BY f.Fecha DESC
    LIMIT 100;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerNotasPorNegocio`(`IdEntidad` INT)
BEGIN
    SELECT n.`id_nota` id, f.`id_cliente` idCliente, c.`Nombre` NombreCliente, n.`tipo_nota` idTipoComprobante,
        DATE_FORMAT(n.fecha, "%d/%m/%Y %h:%i %p") fecha, n.Consecutivo, IFNULL(fn.EstadoEnvio, 0) EstadoEnvio,
        IF(fn.EstadoEnvio = 1, 'Enviado', 'Pendiente') Enviado, IFNULL(fn.EstadoHacienda, 0) EstadoHacienda,
        IF(fn.EstadoHacienda = 1, 'Aceptada', IF(fn.EstadoHacienda = 3, 'Rechazada', 'Pendiente')) Validacion,
        fn.DocumentoPdf, fn.DocumentoRespuesta, fn.Clave,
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
        fr.DocumentoPdf, fr.DocumentoRespuesta, NULL Clave, rd.total Monto
    FROM `tbl_recepcion_documento` rd
    LEFT JOIN sw_cliente.cliente c ON rd.id_cliente = c.IdCliente
    LEFT JOIN facturacionrecepcionhst fr ON rd.id_recepcion_documento = fr.IdRecepcion AND fr.Estado = 1
    WHERE rd.`id_entidad` = IdEntidad
    ORDER BY rd.`id_recepcion_documento` DESC
    LIMIT 100;
END$$

DELIMITER ;
