-- Base de datos: sw_procesos
-- Motivo: Reporte_D151 y Reporte_D151Cliente arman el detalle de Factura/Nota
-- leyendo directo de `tbl_factura`/`tbl_nota` filtrado SOLO por fecha -- nunca
-- verificaban si el documento fue realmente ACEPTADO por Hacienda. Una
-- factura rechazada (o todavía Pendiente, nunca enviada) ya aparecía en el
-- D151 como si fuera una venta real reportable, aunque legalmente nunca se
-- emitió. Se encontró probando reenvíos reales en el ambiente de pruebas
-- (factura 2928, rechazada varias veces el mismo día).
--
-- Fix: se agrega un INNER JOIN a facturacionfacturahst/facturacionnotahst
-- filtrando la fila VIGENTE (Estado=1) y ACEPTADA (EstadoHacienda=1) -- mismo
-- criterio que ya usa el resto del sistema (ObtenerFacturasPorNegocio, etc.)
-- para decidir qué es "Aceptada". El detalle de Recepción ya filtraba por
-- `Estado=1` (fila vigente) pero NO por `EstadoHacienda=1` (aceptada) -- se
-- agrega esa condición también, mismo criterio.
--
-- OJO, esto NO cambia el período que se reporta: sigue agrupando por la
-- fecha de REGISTRO (`f.fecha`/`n.fecha`), no por la fecha en que Hacienda
-- terminó aceptando el documento (que puede ser otro día si hubo reenvíos,
-- ver 2026-10-13_fecha_emision_al_reenviar.sql) -- cambiar a qué período
-- fiscal pertenece un documento reenviado en otro mes es una decisión de
-- negocio aparte, no se resuelve acá.
--
-- `ReporteVentas` (cantidad/valor por producto) tiene la misma falta de
-- filtro, pero no se toca en este script -- no se pidió y es un reporte
-- operativo, no una declaración fiscal como D151.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DROP PROCEDURE IF EXISTS `Reporte_D151`;
DROP PROCEDURE IF EXISTS `Reporte_D151Cliente`;
DROP PROCEDURE IF EXISTS `Reporte_Recepcion`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `Reporte_D151`(IN `fecha_inicio` CHAR(20), IN `fecha_final` CHAR(20), IN `id_entidad` INT)
BEGIN
    CREATE TEMPORARY TABLE reporte(
       id INT NOT NULL AUTO_INCREMENT,
       ident CHAR(3),
       tipo CHAR(20),
       identificacion CHAR(20),
       nombre CHAR(150),
       exento DECIMAL(20,2),
       gravado DECIMAL(20,2),
       exonerado DECIMAL(20,2),
       PRIMARY KEY ( id )
    );

    /*Detalle de facturas -- solo las ACEPTADAS por Hacienda (ffh.EstadoHacienda = 1)*/
    INSERT INTO reporte (ident, tipo, identificacion, nombre, exento, gravado, exonerado)
    SELECT '1', 'Factura' tipo, c.identificacion, c.nombre, SUM(IF(fd.id_tipo_tarifa = 1, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exento,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion = 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) gravado,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion > 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exonerado
    FROM `tbl_factura` f
    INNER JOIN tbl_factura_detalle fd ON f.`id_factura` = fd.id_factura
    INNER JOIN sw_cliente.cliente c ON f.id_cliente = c.idCliente
    INNER JOIN facturacionfacturahst ffh ON ffh.IdFactura = f.id_factura AND ffh.Estado = 1 AND ffh.EstadoHacienda = 1
    WHERE f.id_entidad = id_entidad AND DATE(f.fecha) BETWEEN fecha_inicio AND fecha_final
    GROUP BY c.identificacion
    ORDER BY c.nombre;

    /*Detalle de notas -- solo las ACEPTADAS por Hacienda (fnh.EstadoHacienda = 1)*/
    INSERT INTO reporte (ident, tipo, identificacion, nombre, exento, gravado, exonerado)
    SELECT n.tipo_nota, (CASE WHEN n.tipo_nota = 3 THEN 'N. Crédito' ELSE 'N. Debito' END) tipo, c.identificacion, c.nombre,
    SUM(IF(fd.id_tipo_tarifa = 1, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exento,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion = 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) gravado,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion > 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exonerado
    FROM `tbl_nota` n
    INNER JOIN tbl_factura f ON n.id_factura = f.id_factura
    INNER JOIN tbl_factura_detalle fd ON f.`id_factura` = fd.id_factura
    INNER JOIN sw_cliente.cliente c ON f.id_cliente = c.idCliente
    INNER JOIN facturacionnotahst fnh ON fnh.IdNota = n.id_nota AND fnh.Estado = 1 AND fnh.EstadoHacienda = 1
    WHERE f.id_entidad = id_entidad AND DATE(n.fecha) BETWEEN fecha_inicio AND fecha_final
    GROUP BY c.identificacion, n.tipo_nota
    ORDER BY c.nombre;

    /*Detalle recepcion -- ya filtraba Estado=1 (fila vigente), se agrega EstadoHacienda=1 (aceptada)*/
    INSERT INTO reporte (ident, tipo, identificacion, nombre, exento, gravado, exonerado)
    SELECT CONCAT('5-', id_tipo_comprobante), CONCAT('Recepción - ', CASE WHEN id_tipo_comprobante = 1 THEN 'Fact' WHEN id_tipo_comprobante = 2 THEN 'N. D.' ELSE 'N. C.' END) tipo,
    c.identificacion, c.nombre, (CASE WHEN rd.impuesto = 0 THEN SUM(rd.total * rd.moneda_valor) ELSE 0 END) exento,
    (CASE WHEN rd.impuesto > 0 THEN SUM((rd.total - rd.impuesto) * rd.moneda_valor) ELSE 0 END) gravado, 0 exonerado
    FROM `tbl_recepcion_documento` rd
    INNER JOIN facturacionrecepcionhst frh ON rd.id_recepcion_documento = frh.idRecepcion AND frh.Estado = 1 AND frh.EstadoHacienda = 1
    INNER JOIN sw_cliente.cliente c ON rd.id_cliente = c.idCliente
    WHERE rd.id_entidad = id_entidad AND DATE(frh.fecha) BETWEEN fecha_inicio AND fecha_final
    GROUP BY c.identificacion, id_tipo_comprobante
    ORDER BY c.nombre;

    SELECT r.ident, r.tipo, r.identificacion, r.nombre, SUM(r.exento) exento, SUM(r.gravado) gravado, SUM(r.exonerado) exonerado,
    SUM(r.exento + r.gravado + r.exonerado) subtotal
    FROM reporte r
    GROUP BY r.identificacion, r.ident
    ORDER BY r.nombre;

    DROP TEMPORARY TABLE reporte;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `Reporte_D151Cliente`(IN `fecha_inicio` CHAR(10), IN `fecha_final` CHAR(10), IN `id_entidad` INT, IN `id_cliente` INT)
BEGIN
    CREATE TEMPORARY TABLE reporte(
       id INT NOT NULL AUTO_INCREMENT,
       ident CHAR(3),
       tipo CHAR(20),
       fecha CHAR(20),
       consecutivo CHAR(150),
       exento DECIMAL(20,2),
       gravado DECIMAL(20,2),
       exonerado DECIMAL(20,2),
       PRIMARY KEY ( id )
    );

    /*Detalle de facturas -- solo las ACEPTADAS por Hacienda*/
    INSERT INTO reporte (ident, tipo, fecha, consecutivo, exento, gravado, exonerado)
    SELECT '1', 'Factura' tipo, DATE_FORMAT(f.fecha, "%d/%m/%Y") fecha, f.consecutivo, SUM(IF(fd.id_tipo_tarifa = 1,
    TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exento,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion = 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) gravado,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion > 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exonerado
    FROM `tbl_factura` f
    INNER JOIN tbl_factura_detalle fd ON f.`id_factura` = fd.id_factura
    INNER JOIN facturacionfacturahst ffh ON ffh.IdFactura = f.id_factura AND ffh.Estado = 1 AND ffh.EstadoHacienda = 1
    WHERE f.id_cliente = id_cliente AND f.id_entidad = id_entidad AND DATE(f.fecha) BETWEEN fecha_inicio AND fecha_final
    GROUP BY f.consecutivo
    ORDER BY DATE(f.fecha);

    /*Detalle de notas -- solo las ACEPTADAS por Hacienda*/
    INSERT INTO reporte (ident, tipo, fecha, consecutivo, exento, gravado, exonerado)
    SELECT n.tipo_nota, (CASE WHEN n.tipo_nota = 3 THEN 'N. Crédito' ELSE 'N. Debito' END) tipo, DATE_FORMAT(n.fecha, "%d/%m/%Y") fecha, n.consecutivo,
    SUM(IF(fd.id_tipo_tarifa = 1, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exento,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion = 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) gravado,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion > 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exonerado
    FROM `tbl_nota` n
    INNER JOIN tbl_factura f ON n.id_factura = f.id_factura
    INNER JOIN tbl_factura_detalle fd ON f.`id_factura` = fd.id_factura
    INNER JOIN facturacionnotahst fnh ON fnh.IdNota = n.id_nota AND fnh.Estado = 1 AND fnh.EstadoHacienda = 1
    WHERE f.id_cliente = id_cliente AND f.id_entidad = id_entidad AND DATE(n.fecha) BETWEEN fecha_inicio AND fecha_final
    GROUP BY n.consecutivo
    ORDER BY DATE(n.fecha);

    /*Detalle recepcion -- ya filtraba Estado=1 (fila vigente), se agrega EstadoHacienda=1 (aceptada)*/
    INSERT INTO reporte (ident, tipo, fecha, consecutivo, exento, gravado, exonerado)
    SELECT CONCAT('5-', id_tipo_comprobante), CONCAT('Recepción - ',
    IF(id_tipo_comprobante = 1, 'Fact', IF(id_tipo_comprobante = 2, 'N. D.', 'N. C.'))) tipo,
    DATE_FORMAT(frh.fecha, "%d/%m/%Y") fecha, frh.consecutivo, IF(rd.impuesto = 0, SUM(rd.total  * rd.moneda_valor), 0) exento,
    IF(rd.impuesto > 0, SUM((rd.total - rd.impuesto) * rd.moneda_valor), 0) gravado, 0 exonerado
    FROM `tbl_recepcion_documento` rd
    INNER JOIN facturacionrecepcionhst frh ON rd.id_recepcion_documento = frh.idRecepcion AND frh.Estado = 1 AND frh.EstadoHacienda = 1
    WHERE rd.id_cliente = id_cliente AND rd.id_entidad = id_entidad AND DATE(frh.fecha) BETWEEN fecha_inicio AND fecha_final
    GROUP BY frh.consecutivo
    ORDER BY DATE(frh.fecha);

    SELECT r.ident, r.tipo, r.fecha, r.consecutivo, r.exento, r.gravado, r.exonerado,
    SUM(r.exento + r.gravado + r.exonerado) subtotal
    FROM reporte r
    GROUP BY r.consecutivo
    ORDER BY STR_TO_DATE(r.fecha,'%d/%m/%Y');

    DROP TEMPORARY TABLE reporte;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `Reporte_Recepcion`(IN `fecha_inicio` CHAR(10), IN `fecha_final` CHAR(10), IN `id_entidad` INT)
BEGIN
    CREATE TEMPORARY TABLE reporte(
       id INT NOT NULL AUTO_INCREMENT,
       ident CHAR(3),
       tipo CHAR(20),
       identificacion CHAR(20),
       nombre CHAR(150),
       exento DECIMAL(20,2),
       gravado DECIMAL(20,2),
       exonerado DECIMAL(20,2),
       PRIMARY KEY ( id )
    );

    /*Detalle recepcion -- ya filtraba Estado=1 (fila vigente), se agrega EstadoHacienda=1 (aceptada)*/
    INSERT INTO reporte (ident, tipo, identificacion, nombre, exento, gravado, exonerado)
    SELECT CONCAT('5-', id_tipo_comprobante), CONCAT('Recepción - ', CASE WHEN id_tipo_comprobante = 1 THEN 'Fact' WHEN id_tipo_comprobante = 2
    THEN 'N. D.' ELSE 'N. C.' END) tipo,
    c.identificacion, c.nombre, (CASE WHEN rd.impuesto = 0 THEN SUM(rd.total * rd.moneda_valor) ELSE 0 END) exento,
    (CASE WHEN rd.impuesto > 0 THEN SUM((rd.total - rd.impuesto) * rd.moneda_valor) ELSE 0 END) gravado, 0 exonerado
    FROM `tbl_recepcion_documento` rd
    INNER JOIN sw_cliente.cliente c ON rd.`id_cliente` = c.`idCliente`
    INNER JOIN facturacionrecepcionhst frh ON rd.id_recepcion_documento = frh.idRecepcion AND frh.Estado = 1 AND frh.EstadoHacienda = 1
    WHERE rd.id_entidad = id_entidad AND DATE(frh.fecha) BETWEEN fecha_inicio AND fecha_final
    GROUP BY c.identificacion, id_tipo_comprobante
    ORDER BY c.nombre;

    SELECT r.ident, r.tipo, r.identificacion, r.nombre, SUM(r.exento) exento, SUM(r.gravado) gravado, SUM(r.exonerado) exonerado,
    SUM(r.exento + r.gravado + r.exonerado) subtotal
    FROM reporte r
    GROUP BY r.identificacion, r.ident
    ORDER BY r.nombre;

    DROP TEMPORARY TABLE reporte;
END$$

DELIMITER ;
