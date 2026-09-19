-- Base de datos: sw_procesos
-- Motivo: primera versión en git de las SP que arman los reportes fiscales
-- heredados del sistema PHP anterior (AntiguoSistemaReportes/) -- viven en la
-- base real de producción desde 2026-08-03, pero nunca habían quedado
-- versionadas. Este script las captura tal cual están en producción, sin
-- cambiar la lógica de negocio (exoneración tratada binaria: una línea con
-- exoneración manda TODO su monto a "exonerado", sin prorratear por el
-- porcentaje real -- a propósito, para no cambiar de método de cálculo en
-- medio de un período fiscal ya reportado a Hacienda; Factura sí prorratea,
-- pero eso es para lo que ve el cliente en su PDF, no para este reporte).
--
-- Se quitaron los bloques ya comentados en producción que consultaban bases
-- del sistema previo a este (bd_sysdef_rioclaro, bd_admin_sistema, etc.) --
-- ese sistema ya no existe, esos bloques eran ruido muerto.
--
-- Reporte_D151 / Reporte_D151Cliente: desglose exento/gravado/exonerado de
-- Factura + Nota + Recepción, agrupado por tercero (D151) o por documento
-- individual de un cliente (D151Cliente). Reporte_Recepcion: mismo desglose,
-- pero solo de Recepción. ReporteVentas: cantidad/valor vendido por producto
-- (categoria=1 = Materiales, ver tbl_opcion_venta).
--
-- Producción: ya aplicado (esto documenta lo que ya existe, no un cambio nuevo).
-- Aplicar en un stack nuevo (Docker/XAMPP limpio) con:
--   mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DROP PROCEDURE IF EXISTS `ReporteVentas`;
DROP PROCEDURE IF EXISTS `Reporte_D151`;
DROP PROCEDURE IF EXISTS `Reporte_D151Cliente`;
DROP PROCEDURE IF EXISTS `Reporte_Recepcion`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ReporteVentas`(IN `fecha1` CHAR(10), IN `fecha2` CHAR(10), IN `idEntidad` INT)
BEGIN
    SELECT
        op.`opcion` AS Producto,
        FORMAT(SUM(fd.`cantidad`), 2) AS Cantidad,
        FORMAT(SUM(fd.`cantidad` * fd.`precio`), 2) AS Valor
    FROM `tbl_factura` f
        INNER JOIN tbl_factura_detalle fd ON f.id_factura = fd.id_factura
        INNER JOIN sw_administracion.tbl_opcion_venta op ON fd.id_opcion_venta = op.id_opcion_venta AND op.categoria = 1
    WHERE f.id_entidad = idEntidad AND DATE(f.fecha) BETWEEN fecha1 AND fecha2
    GROUP BY op.`opcion`;
END$$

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

    /*Detalle de facturas*/
    INSERT INTO reporte (ident, tipo, identificacion, nombre, exento, gravado, exonerado)
    SELECT '1', 'Factura' tipo, c.identificacion, c.nombre, SUM(IF(fd.id_tipo_tarifa = 1, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exento,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion = 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) gravado,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion > 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exonerado
    FROM `tbl_factura` f
    INNER JOIN tbl_factura_detalle fd ON f.`id_factura` = fd.id_factura
    INNER JOIN sw_cliente.cliente c ON f.id_cliente = c.idCliente
    WHERE f.id_entidad = id_entidad AND DATE(f.fecha) BETWEEN fecha_inicio AND fecha_final
    GROUP BY c.identificacion
    ORDER BY c.nombre;

    /*Detalle de notas*/
    INSERT INTO reporte (ident, tipo, identificacion, nombre, exento, gravado, exonerado)
    SELECT n.tipo_nota, (CASE WHEN n.tipo_nota = 3 THEN 'N. Crédito' ELSE 'N. Debito' END) tipo, c.identificacion, c.nombre,
    SUM(IF(fd.id_tipo_tarifa = 1, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exento,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion = 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) gravado,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion > 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exonerado
    FROM `tbl_nota` n
    INNER JOIN tbl_factura f ON n.id_factura = f.id_factura
    INNER JOIN tbl_factura_detalle fd ON f.`id_factura` = fd.id_factura
    INNER JOIN sw_cliente.cliente c ON f.id_cliente = c.idCliente
    WHERE f.id_entidad = id_entidad AND DATE(n.fecha) BETWEEN fecha_inicio AND fecha_final
    GROUP BY c.identificacion, n.tipo_nota
    ORDER BY c.nombre;

    /*Detalle recepcion*/
    INSERT INTO reporte (ident, tipo, identificacion, nombre, exento, gravado, exonerado)
    SELECT CONCAT('5-', id_tipo_comprobante), CONCAT('Recepción - ', CASE WHEN id_tipo_comprobante = 1 THEN 'Fact' WHEN id_tipo_comprobante = 2 THEN 'N. D.' ELSE 'N. C.' END) tipo,
    c.identificacion, c.nombre, (CASE WHEN rd.impuesto = 0 THEN SUM(rd.total * rd.moneda_valor) ELSE 0 END) exento,
    (CASE WHEN rd.impuesto > 0 THEN SUM((rd.total - rd.impuesto) * rd.moneda_valor) ELSE 0 END) gravado, 0 exonerado
    FROM `tbl_recepcion_documento` rd
    INNER JOIN facturacionrecepcionhst frh ON rd.id_recepcion_documento = frh.idRecepcion AND frh.Estado = 1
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

    /*Detalle de facturas*/
    INSERT INTO reporte (ident, tipo, fecha, consecutivo, exento, gravado, exonerado)
    SELECT '1', 'Factura' tipo, DATE_FORMAT(f.fecha, "%d/%m/%Y") fecha, f.consecutivo, SUM(IF(fd.id_tipo_tarifa = 1,
    TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exento,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion = 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) gravado,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion > 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exonerado
    FROM `tbl_factura` f
    INNER JOIN tbl_factura_detalle fd ON f.`id_factura` = fd.id_factura
    WHERE f.id_cliente = id_cliente AND f.id_entidad = id_entidad AND DATE(f.fecha) BETWEEN fecha_inicio AND fecha_final
    GROUP BY f.consecutivo
    ORDER BY DATE(f.fecha);

    /*Detalle de notas*/
    INSERT INTO reporte (ident, tipo, fecha, consecutivo, exento, gravado, exonerado)
    SELECT n.tipo_nota, (CASE WHEN n.tipo_nota = 3 THEN 'N. Crédito' ELSE 'N. Debito' END) tipo, DATE_FORMAT(n.fecha, "%d/%m/%Y") fecha, n.consecutivo,
    SUM(IF(fd.id_tipo_tarifa = 1, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exento,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion = 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) gravado,
    SUM(IF(fd.id_tipo_tarifa > 1 AND fd.id_exoneracion > 0, TRUNCATE(fd.cantidad * fd.precio, 2), 0)) exonerado
    FROM `tbl_nota` n
    INNER JOIN tbl_factura f ON n.id_factura = f.id_factura
    INNER JOIN tbl_factura_detalle fd ON f.`id_factura` = fd.id_factura
    WHERE f.id_cliente = id_cliente AND f.id_entidad = id_entidad AND DATE(n.fecha) BETWEEN fecha_inicio AND fecha_final
    GROUP BY n.consecutivo
    ORDER BY DATE(n.fecha);

    /*Detalle recepcion*/
    INSERT INTO reporte (ident, tipo, fecha, consecutivo, exento, gravado, exonerado)
    SELECT CONCAT('5-', id_tipo_comprobante), CONCAT('Recepción - ',
    IF(id_tipo_comprobante = 1, 'Fact', IF(id_tipo_comprobante = 2, 'N. D.', 'N. C.'))) tipo,
    DATE_FORMAT(frh.fecha, "%d/%m/%Y") fecha, frh.consecutivo, IF(rd.impuesto = 0, SUM(rd.total  * rd.moneda_valor), 0) exento,
    IF(rd.impuesto > 0, SUM((rd.total - rd.impuesto) * rd.moneda_valor), 0) gravado, 0 exonerado
    FROM `tbl_recepcion_documento` rd
    INNER JOIN facturacionrecepcionhst frh ON rd.id_recepcion_documento = frh.idRecepcion AND frh.Estado = 1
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

    /*Detalle recepcion*/
    INSERT INTO reporte (ident, tipo, identificacion, nombre, exento, gravado, exonerado)
    SELECT CONCAT('5-', id_tipo_comprobante), CONCAT('Recepción - ', CASE WHEN id_tipo_comprobante = 1 THEN 'Fact' WHEN id_tipo_comprobante = 2
    THEN 'N. D.' ELSE 'N. C.' END) tipo,
    c.identificacion, c.nombre, (CASE WHEN rd.impuesto = 0 THEN SUM(rd.total * rd.moneda_valor) ELSE 0 END) exento,
    (CASE WHEN rd.impuesto > 0 THEN SUM((rd.total - rd.impuesto) * rd.moneda_valor) ELSE 0 END) gravado, 0 exonerado
    FROM `tbl_recepcion_documento` rd
    INNER JOIN sw_cliente.cliente c ON rd.`id_cliente` = c.`idCliente`
    INNER JOIN facturacionrecepcionhst frh ON rd.id_recepcion_documento = frh.idRecepcion AND frh.Estado = 1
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
