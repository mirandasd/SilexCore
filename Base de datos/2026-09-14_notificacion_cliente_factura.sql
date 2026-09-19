-- Base de datos: sw_procesos
-- Motivo: primer paso de "archivar PDF/XML al enviar + notificar al cliente +
-- Reintentar / Reenviar notificación" (ver plan de la sesión). Este script:
--
-- 1. Arregla `ObtenerHistoricoFacturaPorId`, que hoy SIEMPRE da error 500:
--    hace `f.IdFactura` contra `tbl_factura`, cuya columna real es
--    `id_factura` (minúscula) -- `IdFactura` ahí no existe en absoluto, es
--    un error de columna, no una colisión silenciosa como la de AgregarUsuario.
--    Se corrige, se renombra el parámetro a `pIdFactura` (mismo criterio que
--    2026-09-10_agregar_usuario_fix_colision_email.sql, para no repetir el
--    riesgo de colisión con la columna `IdFactura` de facturacionfacturahst),
--    se usa LEFT JOIN con `hst.Estado = 1` (mismo criterio que
--    2026-09-14_factura_por_id_permitir_sin_enviar.sql) y se amplía el SELECT
--    con todo lo que el flujo de envío/notificación necesita leer.
--
-- 2. Agrega `FechaNotificacionCliente`/`CorreoNotificacion` a
--    `facturacionfacturahst` -- no hace falta tabla nueva: la fila de
--    histórico ya vive y muere con cada Clave (un reenvío real tras rechazo
--    inserta una fila nueva vía SP_AgregarHistoricoFactura, que nace con
--    estas 2 columnas en NULL, forzando notificar de nuevo correctamente).
--
-- 3. SP_ActualizarPdfHistoricoFactura: UPDATE puntual de DocumentoPdf, separado
--    de SP_AgregarHistoricoFactura a propósito -- el PDF se genera DESPUÉS de
--    la respuesta de Hacienda, y colgarlo del mismo SP re-dispararía su
--    lógica de Clave/código de seguridad.
--
-- 4. SP_MarcarNotificacionFactura: UPDATE puntual de
--    FechaNotificacionCliente/CorreoNotificacion.
--
-- 5. ObtenerFacturasPorNegocio agrega FechaNotificacionCliente al SELECT
--    (mismo cuerpo que 2026-09-13_listado_documentos_monto_y_clave.sql, sin
--    tocar la subconsulta de Monto) para que la lista/toolbar de silex-app
--    pueda saber si el documento ya se notificó.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

ALTER TABLE `facturacionfacturahst`
    ADD COLUMN IF NOT EXISTS `FechaNotificacionCliente` DATETIME NULL AFTER `EstadoHacienda`,
    ADD COLUMN IF NOT EXISTS `CorreoNotificacion` VARCHAR(255) NULL AFTER `FechaNotificacionCliente`;

DROP PROCEDURE IF EXISTS `ObtenerHistoricoFacturaPorId`;
DROP PROCEDURE IF EXISTS `SP_ActualizarPdfHistoricoFactura`;
DROP PROCEDURE IF EXISTS `SP_MarcarNotificacionFactura`;
DROP PROCEDURE IF EXISTS `ObtenerFacturasPorNegocio`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerHistoricoFacturaPorId`(IN `pIdFactura` INT)
BEGIN
    SELECT f.`id_factura` IdFactura, f.`id_entidad` IdEntidad, f.`id_cliente` IdCliente, f.`consecutivo` Consecutivo,
        hst.`Clave`, DATE_FORMAT(hst.`Fecha`, "%d/%m/%Y %h:%i:%s %p") Fecha,
        hst.`DocumentoXml`, hst.`DocumentoPdf`, hst.`DocumentoRespuesta`,
        hst.`EstadoEnvio`, hst.`EstadoHacienda`, hst.`FechaNotificacionCliente`, hst.`CorreoNotificacion`
    FROM `tbl_factura` f
    LEFT JOIN `facturacionfacturahst` hst ON f.`id_factura` = hst.`IdFactura` AND hst.`Estado` = 1
    WHERE f.`id_factura` = pIdFactura;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `SP_ActualizarPdfHistoricoFactura`(IN `pIdFactura` INT, IN `PathDocumentoPdf` VARCHAR(250), OUT `msj` VARCHAR(100))
BEGIN
    UPDATE `facturacionfacturahst` hst
    SET hst.`DocumentoPdf` = PathDocumentoPdf
    WHERE hst.`IdFactura` = pIdFactura AND hst.`Estado` = 1;

    SET msj = 'Proceso completado';
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `SP_MarcarNotificacionFactura`(IN `pIdFactura` INT, IN `Destinatario` VARCHAR(255), OUT `msj` VARCHAR(100))
BEGIN
    UPDATE `facturacionfacturahst` hst
    SET hst.`FechaNotificacionCliente` = NOW(), hst.`CorreoNotificacion` = Destinatario
    WHERE hst.`IdFactura` = pIdFactura AND hst.`Estado` = 1;

    SET msj = 'Proceso completado';
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerFacturasPorNegocio`(IN `IdEntidad` INT)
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
    WHERE f.`id_entidad` = IdEntidad
    ORDER BY f.Fecha DESC
    LIMIT 100;
END$$

DELIMITER ;
