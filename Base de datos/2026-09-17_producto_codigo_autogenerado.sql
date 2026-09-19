-- Base de datos: sw_administracion
-- Motivo: "Agregar producto" dejaba que la persona escribiera el `codigo` a
-- mano -- el SP ya rechazaba duplicados (SIGNAL '45000'), pero solo DESPUÉS
-- de que alguien intentara guardar, obligando a adivinar/consultar cuál es
-- el siguiente libre. Los códigos reales ya son consecutivos numéricos
-- zero-padded (0001..0085, char(5)) -- se le quita el campo a la persona y
-- el propio SP calcula el siguiente, con el mismo criterio de bloqueo que
-- ya se usó para el consecutivo de facturas
-- (2026-09-10_consecutivo_bloqueo_concurrencia.sql): `FOR UPDATE` sobre el
-- MAX antes de insertar, para que dos altas casi simultáneas no calculen el
-- mismo código.
--
-- AgregarOpcionDeVenta ya NO recibe `codigo` como parámetro -- lo calcula y
-- lo devuelve en el SELECT final. ActualizarOpcionDeVenta no cambia (el
-- código de un producto ya existente no se vuelve a tocar).
--
-- ORDEN: aplicar DESPUES de 2026-09-16_producto_unidad_medida_catalogo.sql. Ambos
-- scripts hacen DROP + CREATE de AgregarOpcionDeVenta con firmas distintas (aquel
-- la deja con `codigo`, este sin `codigo`); la firma que debe quedar viva es la de
-- ESTE script, que es la que llama OpcionVentaRepository.AgregarAsync. Por eso
-- lleva fecha posterior: en orden alfabetico tambien queda despues.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_administracion < este_archivo.sql

DROP PROCEDURE IF EXISTS `AgregarOpcionDeVenta`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `AgregarOpcionDeVenta`(`tipo` VARCHAR(3), `opcion` VARCHAR(200), `unidadMedida` VARCHAR(5), `idUnidadMedida` INT, `categoria` INT)
BEGIN
    DECLARE maxCodigo INT DEFAULT 0;
    DECLARE nuevoCodigo VARCHAR(5);

    IF EXISTS(SELECT * FROM `tbl_opcion_venta` ov WHERE ov.opcion = opcion AND ov.categoria = categoria) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'La opción ya existe para esta categoría';
    END IF;

    -- FOR UPDATE bloquea las filas leídas hasta que termine esta transacción --
    -- así dos altas casi simultáneas no calculan el mismo "siguiente código".
    SELECT IFNULL(MAX(CAST(ov.codigo AS UNSIGNED)), 0) INTO maxCodigo
    FROM `tbl_opcion_venta` ov
    FOR UPDATE;

    SET nuevoCodigo = LPAD(maxCodigo + 1, 4, '0');

    INSERT INTO `tbl_opcion_venta`(`codigo`, `tipo`, `opcion`, `unidad_medida`, `id_unidad_medida`, `categoria`)
    VALUES (nuevoCodigo, tipo, opcion, unidadMedida, idUnidadMedida, categoria);

    SELECT LAST_INSERT_ID() AS IdOpcionVenta, nuevoCodigo AS Codigo, 'Producto agregado correctamente' AS Mensaje;
END$$

DELIMITER ;
