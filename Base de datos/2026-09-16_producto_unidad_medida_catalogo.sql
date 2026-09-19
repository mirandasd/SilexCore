-- Base de datos: sw_administracion
-- Motivo: "Agregar producto" (tbl_opcion_venta) dejaba escribir la unidad de
-- medida como texto libre en vez de usar el catálogo real de Hacienda
-- (sw_hacienda.unidadmedida -- ver 2026-09-16_unidad_medida_codigo.sql). Se
-- agrega `id_unidad_medida` como referencia al catálogo (sin FK real posible,
-- cruza de esquema, mismo criterio que el resto de columnas de catálogo en
-- esta tabla). La columna heredada `unidad_medida` (VARCHAR corto) se
-- mantiene -- sigue siendo NOT NULL y la sigue llenando el frontend con el
-- código real resuelto del catálogo (ej. "m³"), así cualquier lectura vieja
-- que dependa del texto no se rompe. Los productos ya existentes quedan con
-- `id_unidad_medida` NULL (no hay forma automática de mapear texto libre
-- histórico al catálogo real) -- solo los nuevos/editados lo llenan.
--
-- OJO: este script deja AgregarOpcionDeVenta con `codigo` como parametro, pero esa
-- firma queda reemplazada por 2026-09-17_producto_codigo_autogenerado.sql (sin
-- `codigo`), que DEBE aplicarse despues -- el codigo C# solo funciona con esa.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_administracion < este_archivo.sql

ALTER TABLE `tbl_opcion_venta`
    ADD COLUMN IF NOT EXISTS `id_unidad_medida` INT NULL AFTER `unidad_medida`;

DROP PROCEDURE IF EXISTS `AgregarOpcionDeVenta`;
DROP PROCEDURE IF EXISTS `ActualizarOpcionDeVenta`;
DROP PROCEDURE IF EXISTS `ObtenerOpcionesDeVentaPorCategoria`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `AgregarOpcionDeVenta`(`codigo` VARCHAR(5), `tipo` VARCHAR(3), `opcion` VARCHAR(200), `unidadMedida` VARCHAR(5), `idUnidadMedida` INT, `categoria` INT)
BEGIN
    IF EXISTS(SELECT * FROM `tbl_opcion_venta` ov WHERE ov.codigo = codigo) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El código ya existe';
    END IF;

    IF EXISTS(SELECT * FROM `tbl_opcion_venta` ov WHERE ov.opcion = opcion AND ov.categoria = categoria) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'La opción ya existe para esta categoría';
    END IF;

    INSERT INTO `tbl_opcion_venta`(`codigo`, `tipo`, `opcion`, `unidad_medida`, `id_unidad_medida`, `categoria`)
    VALUES (codigo, tipo, opcion, unidadMedida, idUnidadMedida, categoria);

    SELECT LAST_INSERT_ID() AS IdOpcionVenta, 'Producto agregado correctamente' AS Mensaje;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ActualizarOpcionDeVenta`(`idOpcionVenta` INT, `codigo` VARCHAR(5), `tipo` VARCHAR(3), `opcion` VARCHAR(200), `unidadMedida` VARCHAR(5), `idUnidadMedida` INT, `categoria` INT, OUT `msj` VARCHAR(100))
BEGIN
	IF EXISTS(SELECT * FROM `tbl_opcion_venta` ov WHERE ov.codigo = codigo AND ov.id_opcion_venta <> idOpcionVenta) THEN
		SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El código ya existe';
	END IF;

	IF EXISTS(SELECT * FROM `tbl_opcion_venta` ov WHERE ov.opcion = opcion AND ov.categoria = categoria AND ov.id_opcion_venta <> idOpcionVenta) THEN
		SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'La opción ya existe para esta categoría';
	END IF;

	IF msj = '' OR msj IS NULL THEN
		UPDATE `tbl_opcion_venta` ov
		SET `codigo`=codigo,
			`tipo`=tipo,
			`opcion`=opcion,
			`unidad_medida`=unidadMedida,
			`id_unidad_medida`=idUnidadMedida,
			`categoria`=categoria
		WHERE ov.id_opcion_venta = idOpcionVenta;
		SET msj = 'Opción de venta actualizada correctamente';
	END IF;

END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerOpcionesDeVentaPorCategoria`(`IdCategoria` INT)
BEGIN
    SELECT ov.`id_opcion_venta` IdOpcionVenta, ov.`codigo`, ov.tipo, ov.`unidad_medida` unidadMedida, ov.`id_unidad_medida` IdUnidadMedida, ov.`categoria`, ov.opcion,
           ov.`codigoCabys`, ov.`detalleCabys`, ov.`estado` Estado
    FROM `tbl_opcion_venta` ov
    WHERE ov.categoria = IdCategoria;
END$$

DELIMITER ;
