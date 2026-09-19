-- Base de datos: sw_cliente (usa nombres calificados de sw_procesos: aplicar con un usuario que vea ambas)
-- Motivo: hay cedulas repetidas entre clientes (12 en la copia de prueba). Nacieron porque la
-- busqueda por cedula en digitos no encontraba a los clientes guardados con guiones ("3-102-222794")
-- y facturacion ofrecia crearlos de nuevo desde Hacienda (ya corregido en
-- 2026-09-18_cliente_buscar_identificacion_sin_guiones.sql).
--
-- OJO: cedula repetida NO siempre significa el mismo cliente -- a veces una de las dos esta mal
-- escrita (ej. una recepcion de "Iglesia Catolica La Julieta" con la cedula de "Altos de la Bonita").
-- Unirlos reasignaria facturas historicas al cliente equivocado. Por eso el proceso es en dos pasos
-- y con revision:
--
--   1) CALL PlanearFusionClientesDuplicados();
--      Llena `cliente_fusion_plan` con un renglon por cliente a eliminar: cual se CONSERVA (el validado
--      con Hacienda; si ninguno o ambos, el de mas documentos; luego el de cedula sin guiones; luego el
--      de menor id) y `misma_entidad` = 1 si los nombres parecen la misma entidad (comparados sin
--      mayusculas/acentos/puntuacion ni tipo de sociedad). Los de misma_entidad = 0 NO se aplican solos:
--      se revisan a mano y, si de verdad son el mismo, se marcan:
--          UPDATE sw_cliente.cliente_fusion_plan SET aprobado = 1 WHERE id_eliminar = N;
--      (por id_eliminar, no por id_plan: los id_plan cambian cada vez que se vuelve a planear). Si el que
--      conviene conservar es el otro, cambiar id_conservar / id_eliminar del renglon antes de aprobarlo.
--
--   2) CALL AplicarFusionClientesDuplicados(1);   -- simulacion: solo muestra que se movera
--      CALL AplicarFusionClientesDuplicados(0);   -- aplica (todo o nada, en una transaccion)
--      Por cada renglon elegible: pasa las facturas, recepciones y exoneraciones del cliente a eliminar
--      al que se conserva; le completa al conservado lo que le falte (correo, telefono, direccion,
--      ubicacion, regimen y actividades); y borra el duplicado. ANTES de tocar nada guarda en
--      `cliente_fusion_log` el respaldo del cliente eliminado y los ids de todo lo que se movio, para
--      poder revertirlo a mano.
--
-- NO toca sw_administracion.sis_ruta_archivos: su columna `id_cliente` guarda el id del NEGOCIO (1-6),
-- no de un cliente. Los clientes sin cedula o con cedula mal formada no se tocan (se conservan como
-- historial).
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_cliente < este_archivo.sql

CREATE TABLE IF NOT EXISTS `cliente_fusion_plan` (
    `id_plan` INT NOT NULL AUTO_INCREMENT,
    `cedula` VARCHAR(30) NOT NULL,
    `id_conservar` INT NOT NULL,
    `id_eliminar` INT NOT NULL,
    `nombre_conservar` VARCHAR(150) NULL,
    `nombre_eliminar` VARCHAR(150) NULL,
    `motivo` VARCHAR(200) NULL,
    `misma_entidad` TINYINT(1) NOT NULL DEFAULT 0,
    `aprobado` TINYINT(1) NOT NULL DEFAULT 0,
    `aplicado_en` DATETIME NULL,
    PRIMARY KEY (`id_plan`),
    UNIQUE KEY `uq_fusion_eliminar` (`id_eliminar`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

CREATE TABLE IF NOT EXISTS `cliente_fusion_log` (
    `id_log` INT NOT NULL AUTO_INCREMENT,
    `fecha` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `id_conservado` INT NOT NULL,
    `id_eliminado` INT NOT NULL,
    `cedula` VARCHAR(30) NULL,
    `nombre_conservado` VARCHAR(150) NULL,
    `nombre_eliminado` VARCHAR(150) NULL,
    `facturas_movidas` LONGTEXT NULL,
    `recepciones_movidas` LONGTEXT NULL,
    `exoneraciones_movidas` LONGTEXT NULL,
    `regimenes_eliminado` VARCHAR(200) NULL,
    `actividades_eliminado` LONGTEXT NULL,
    `respaldo_cliente` LONGTEXT NULL,
    PRIMARY KEY (`id_log`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

DROP FUNCTION IF EXISTS `NombreClienteNormalizado`;
DROP PROCEDURE IF EXISTS `PlanearFusionClientesDuplicados`;
DROP PROCEDURE IF EXISTS `AplicarFusionClientesDuplicados`;

DELIMITER $$

-- "KERLING  S.A." y "Kerling Sociedad Anonima" -> "kerling". La comparacion posterior usa el collation
-- utf8mb4_general_ci, que ya ignora mayusculas y acentos.
CREATE FUNCTION `NombreClienteNormalizado`(`pNombre` VARCHAR(150)) RETURNS VARCHAR(400) CHARSET utf8mb4 DETERMINISTIC
BEGIN
    DECLARE n VARCHAR(400);
    SET n = CONCAT(' ', REGEXP_REPLACE(LOWER(IFNULL(pNombre, '')), '[.,;:()/&_-]+', ' '), ' ');
    SET n = REGEXP_REPLACE(n, ' +', ' ');
    -- dos pasadas: dos palabras vecinas a quitar comparten el espacio del medio
    SET n = REGEXP_REPLACE(n, ' (sociedad anonima|sociedad de responsabilidad limitada|limitada|ltda|s a|sa|s r l|srl|sociedad) ', ' ');
    SET n = REGEXP_REPLACE(n, ' (sociedad anonima|sociedad de responsabilidad limitada|limitada|ltda|s a|sa|s r l|srl|sociedad) ', ' ');
    RETURN TRIM(REGEXP_REPLACE(n, ' +', ' '));
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `PlanearFusionClientesDuplicados`()
BEGIN
    -- Se recalcula lo que no se ha aplicado ni aprobado a mano; lo aprobado se respeta.
    DELETE FROM `cliente_fusion_plan` WHERE `aplicado_en` IS NULL AND `aprobado` = 0;

    DROP TEMPORARY TABLE IF EXISTS `tmp_dup`;
    DROP TEMPORARY TABLE IF EXISTS `tmp_dup_b`;
    DROP TEMPORARY TABLE IF EXISTS `tmp_keeper`;

    CREATE TEMPORARY TABLE `tmp_dup` AS
    SELECT c.`IdCliente` AS id, REPLACE(REPLACE(TRIM(c.`Identificacion`), '-', ''), ' ', '') AS cedula,
           c.`Nombre` AS nombre, c.`Identificacion` AS original,
           (SELECT COUNT(*) FROM `clienteregimen` r WHERE r.`idCliente` = c.`IdCliente`) AS regimenes,
           (SELECT COUNT(*) FROM sw_procesos.`tbl_factura` f WHERE f.`id_cliente` = c.`IdCliente`)
         + (SELECT COUNT(*) FROM sw_procesos.`tbl_recepcion_documento` d WHERE d.`id_cliente` = c.`IdCliente`)
         + (SELECT COUNT(*) FROM sw_procesos.`tbl_exoneracion` e WHERE e.`id_cliente` = c.`IdCliente`) AS documentos
    FROM `cliente` c
    WHERE TRIM(IFNULL(c.`Identificacion`, '')) <> ''
      AND REPLACE(REPLACE(TRIM(c.`Identificacion`), '-', ''), ' ', '') IN (
            SELECT d.cedula FROM (
                SELECT REPLACE(REPLACE(TRIM(`Identificacion`), '-', ''), ' ', '') AS cedula
                FROM `cliente` WHERE TRIM(IFNULL(`Identificacion`, '')) <> ''
                GROUP BY cedula HAVING COUNT(*) > 1) d);

    CREATE TEMPORARY TABLE `tmp_dup_b` AS SELECT * FROM `tmp_dup`;

    -- Cual se conserva: validado con Hacienda > mas documentos > cedula sin guiones/espacios > menor id
    CREATE TEMPORARY TABLE `tmp_keeper` AS
    SELECT cedula,
           CAST(SUBSTRING_INDEX(GROUP_CONCAT(id ORDER BY (regimenes > 0) DESC, documentos DESC,
                (original NOT LIKE '%-%' AND original NOT LIKE '% %') DESC, id ASC), ',', 1) AS UNSIGNED) AS id_conservar
    FROM `tmp_dup` GROUP BY cedula;

    INSERT INTO `cliente_fusion_plan`
        (`cedula`, `id_conservar`, `id_eliminar`, `nombre_conservar`, `nombre_eliminar`, `motivo`, `misma_entidad`)
    SELECT d.cedula, k.id_conservar, d.id, dk.nombre, d.nombre,
           CASE
               WHEN dk.regimenes > 0 AND d.regimenes = 0 THEN 'Conserva el cliente validado con Hacienda'
               WHEN dk.documentos > d.documentos THEN CONCAT('Conserva el que tiene mas documentos (', dk.documentos, ' vs ', d.documentos, ')')
               ELSE 'Mismo nivel: conserva el de cedula sin guiones / menor id'
           END,
           IF(LEAST(CHAR_LENGTH(NombreClienteNormalizado(dk.nombre)), CHAR_LENGTH(NombreClienteNormalizado(d.nombre))) >= 5
              AND (NombreClienteNormalizado(dk.nombre) = NombreClienteNormalizado(d.nombre)
                   OR NombreClienteNormalizado(dk.nombre) LIKE CONCAT('%', NombreClienteNormalizado(d.nombre), '%')
                   OR NombreClienteNormalizado(d.nombre) LIKE CONCAT('%', NombreClienteNormalizado(dk.nombre), '%')), 1, 0)
    FROM `tmp_dup` d
    INNER JOIN `tmp_keeper` k ON k.cedula = d.cedula AND d.id <> k.id_conservar
    INNER JOIN `tmp_dup_b` dk ON dk.id = k.id_conservar
    WHERE NOT EXISTS (SELECT 1 FROM `cliente_fusion_plan` p WHERE p.`id_eliminar` = d.id);

    DROP TEMPORARY TABLE IF EXISTS `tmp_dup`;
    DROP TEMPORARY TABLE IF EXISTS `tmp_dup_b`;
    DROP TEMPORARY TABLE IF EXISTS `tmp_keeper`;

    SELECT p.`id_plan`, p.`cedula`, p.`id_conservar`, p.`nombre_conservar`, p.`id_eliminar`, p.`nombre_eliminar`,
           p.`motivo`, p.`misma_entidad`, p.`aprobado`,
           IF(p.`misma_entidad` = 1 OR p.`aprobado` = 1, 'SE APLICA', 'REVISAR A MANO') AS estado
    FROM `cliente_fusion_plan` p WHERE p.`aplicado_en` IS NULL ORDER BY p.`misma_entidad` DESC, p.`id_plan`;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `AplicarFusionClientesDuplicados`(IN `pSimular` TINYINT)
BEGIN
    DECLARE hecho INT DEFAULT 0;
    DECLARE vPlan INT;
    DECLARE vK INT;
    DECLARE vL INT;
    DECLARE cur CURSOR FOR
        SELECT `id_plan`, `id_conservar`, `id_eliminar` FROM `cliente_fusion_plan`
        WHERE `aplicado_en` IS NULL AND (`misma_entidad` = 1 OR `aprobado` = 1) ORDER BY `id_plan`;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET hecho = 1;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET SESSION group_concat_max_len = 1000000;

    IF pSimular = 1 THEN
        SELECT p.`id_plan`, p.`cedula`,
               p.`id_conservar`, p.`nombre_conservar`, p.`id_eliminar`, p.`nombre_eliminar`, p.`motivo`,
               (SELECT COUNT(*) FROM sw_procesos.`tbl_factura` f WHERE f.`id_cliente` = p.`id_eliminar`) AS facturas_a_mover,
               (SELECT COUNT(*) FROM sw_procesos.`tbl_recepcion_documento` d WHERE d.`id_cliente` = p.`id_eliminar`) AS recepciones_a_mover,
               (SELECT COUNT(*) FROM sw_procesos.`tbl_exoneracion` e WHERE e.`id_cliente` = p.`id_eliminar`) AS exoneraciones_a_mover
        FROM `cliente_fusion_plan` p
        WHERE p.`aplicado_en` IS NULL AND (p.`misma_entidad` = 1 OR p.`aprobado` = 1) ORDER BY p.`id_plan`;
    ELSE
        START TRANSACTION;
        OPEN cur;
        fusion: LOOP
            FETCH cur INTO vPlan, vK, vL;
            IF hecho = 1 THEN LEAVE fusion; END IF;

            -- si alguno ya no existe (se corrio antes) no hay nada que hacer
            IF (SELECT COUNT(*) FROM `cliente` WHERE `IdCliente` IN (vK, vL)) = 2 THEN

                -- 1) respaldo ANTES de tocar nada
                INSERT INTO `cliente_fusion_log`
                    (`id_conservado`, `id_eliminado`, `cedula`, `nombre_conservado`, `nombre_eliminado`,
                     `facturas_movidas`, `recepciones_movidas`, `exoneraciones_movidas`,
                     `regimenes_eliminado`, `actividades_eliminado`, `respaldo_cliente`)
                SELECT vK, vL, p.`cedula`, p.`nombre_conservar`, p.`nombre_eliminar`,
                       (SELECT GROUP_CONCAT(f.`id_factura`) FROM sw_procesos.`tbl_factura` f WHERE f.`id_cliente` = vL),
                       (SELECT GROUP_CONCAT(d.`id_recepcion_documento`) FROM sw_procesos.`tbl_recepcion_documento` d WHERE d.`id_cliente` = vL),
                       (SELECT GROUP_CONCAT(e.`id_exoneracion`) FROM sw_procesos.`tbl_exoneracion` e WHERE e.`id_cliente` = vL),
                       (SELECT GROUP_CONCAT(r.`idRegimen`) FROM `clienteregimen` r WHERE r.`idCliente` = vL),
                       (SELECT GROUP_CONCAT(CONCAT(a.`idActividad`, ':', IFNULL(a.`estado`, 1))) FROM `clienteactividad` a WHERE a.`idCliente` = vL),
                       (SELECT JSON_OBJECT('IdCliente', c.`IdCliente`, 'IdTipoIdentificacion', c.`IdTipoIdentificacion`,
                                           'Identificacion', c.`Identificacion`, 'Nombre', c.`Nombre`, 'CodigoPais', c.`CodigoPais`,
                                           'Telefono', c.`Telefono`, 'IdProvincia', c.`IdProvincia`, 'IdCanton', c.`IdCanton`,
                                           'IdDistrito', c.`IdDistrito`, 'Direccion', c.`Direccion`, 'Correo', c.`Correo`, 'Estado', c.`Estado`)
                        FROM `cliente` c WHERE c.`IdCliente` = vL)
                FROM `cliente_fusion_plan` p WHERE p.`id_plan` = vPlan;

                -- 2) los documentos pasan al cliente que se conserva
                UPDATE sw_procesos.`tbl_factura` SET `id_cliente` = vK WHERE `id_cliente` = vL;
                UPDATE sw_procesos.`tbl_recepcion_documento` SET `id_cliente` = vK WHERE `id_cliente` = vL;
                UPDATE sw_procesos.`tbl_exoneracion` SET `id_cliente` = vK WHERE `id_cliente` = vL;

                -- 3) al conservado se le completa lo que le falte con lo del duplicado
                UPDATE `cliente` k INNER JOIN `cliente` l ON l.`IdCliente` = vL
                SET k.`Correo`     = IF(IFNULL(TRIM(k.`Correo`), '') = '', l.`Correo`, k.`Correo`),
                    k.`Telefono`   = IF(IFNULL(TRIM(k.`Telefono`), '') = '', l.`Telefono`, k.`Telefono`),
                    k.`CodigoPais` = IF(IFNULL(TRIM(k.`Telefono`), '') = '' AND IFNULL(TRIM(l.`Telefono`), '') <> '', l.`CodigoPais`, k.`CodigoPais`),
                    k.`Direccion`  = IF(IFNULL(TRIM(k.`Direccion`), '') = '', l.`Direccion`, k.`Direccion`),
                    k.`IdDistrito` = IF(IFNULL(k.`IdProvincia`, 0) = 0, l.`IdDistrito`, k.`IdDistrito`),
                    k.`IdCanton`   = IF(IFNULL(k.`IdProvincia`, 0) = 0, l.`IdCanton`, k.`IdCanton`),
                    k.`IdProvincia`= IF(IFNULL(k.`IdProvincia`, 0) = 0, l.`IdProvincia`, k.`IdProvincia`)
                WHERE k.`IdCliente` = vK;

                INSERT IGNORE INTO `clienteregimen` (`idCliente`, `idRegimen`, `estado`)
                SELECT vK, r.`idRegimen`, r.`estado` FROM `clienteregimen` r
                WHERE r.`idCliente` = vL AND NOT EXISTS (SELECT 1 FROM `clienteregimen` x WHERE x.`idCliente` = vK);

                INSERT IGNORE INTO `clienteactividad` (`idCliente`, `idActividad`, `estado`)
                SELECT vK, a.`idActividad`, a.`estado` FROM `clienteactividad` a
                WHERE a.`idCliente` = vL AND NOT EXISTS (SELECT 1 FROM `clienteactividad` x WHERE x.`idCliente` = vK);

                -- 4) se elimina el duplicado (sus vinculos primero: hay llaves foraneas)
                DELETE FROM `clienteregimen` WHERE `idCliente` = vL;
                DELETE FROM `clienteactividad` WHERE `idCliente` = vL;
                DELETE FROM `clienteexoneracion` WHERE `idCliente` = vL;
                DELETE FROM `cliente` WHERE `IdCliente` = vL;
            END IF;

            UPDATE `cliente_fusion_plan` SET `aplicado_en` = NOW() WHERE `id_plan` = vPlan;
        END LOOP;
        CLOSE cur;
        COMMIT;

        SELECT COUNT(*) AS fusiones_aplicadas FROM `cliente_fusion_plan` WHERE `aplicado_en` IS NOT NULL;
    END IF;
END$$

DELIMITER ;
