-- Base de datos: sw_procesos
-- Motivo: revisión de QA encontró que AgregarNotaCredito no valida que
-- `idFactura` exista antes de insertar -- registrar una nota con un id_factura
-- inventado (ej. 999999) se aceptaba sin error, creando una fila huérfana en
-- tbl_nota (sin FK real hacia tbl_factura, solo un índice). Verificado en
-- producción: 0 notas huérfanas históricas hoy, así que este gap no había
-- causado daño real todavía -- se corrige para que no empiece a pasar.
--
-- No se agrega una FK real (tbl_nota.id_factura sigue sin índice de llave
-- foránea, mismo criterio que el resto del esquema legado) -- se valida a mano
-- dentro del SP, igual que el resto de validaciones de negocio de este sistema.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DROP PROCEDURE IF EXISTS `AgregarNotaCredito`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `AgregarNotaCredito`(`idFactura` INT, `idAccion` INT, `consecutivo` VARCHAR(20), `detalle` VARCHAR(180), OUT `msj` VARCHAR(100))
BEGIN
    DECLARE existeFactura INT DEFAULT 0;

    SELECT COUNT(*) INTO existeFactura FROM `tbl_factura` WHERE `id_factura` = idFactura;

    IF existeFactura = 0 THEN
        SET msj = CONCAT('No existe la factura #', idFactura, ' referenciada.');
    ELSE
        INSERT INTO `tbl_nota`
        (
                `id_factura`, `tipo_nota`, `consecutivo`, `id_accion`, `detalle`
        )
        VALUES
        (idFactura, 3, consecutivo, idAccion, detalle);
        SET msj = LAST_INSERT_ID();

        IF idAccion = 1 THEN
            UPDATE `tbl_factura` SET `estado` = 0 WHERE `id_factura` = idFactura;
            UPDATE `tbl_factura_detalle` SET `estado` = 0 WHERE `id_factura` = idFactura;
        END IF;
    END IF;
END$$

DELIMITER ;
