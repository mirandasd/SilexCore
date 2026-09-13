-- Habilita la pantalla de administración de productos (tbl_opcion_venta) en
-- silex-app. El backend ya tenía AgregarOpcionDeVenta/ActualizarOpcionDeVenta/
-- ActivarOpcionDeVenta/EliminarOpcionDeVenta desde hace tiempo, pero nunca se
-- habían conectado a la capa de C#/API -- por eso hacían falta dos ajustes:
--
-- 1. AgregarOpcionDeVenta no devolvía el id del producto recién creado (solo
--    un mensaje de texto por OUT), así que no había forma de asignarle un
--    CABYS justo después de crearlo. Se cambia al mismo patrón que ya usa
--    AgregarCliente: un SELECT final con LAST_INSERT_ID() + mensaje.
-- 2. ObtenerOpcionesDeVentaPorCategoria filtraba estado=1 y no traía el
--    estado -- perfecto para el selector de "Nueva factura" (no debe listar
--    productos desactivados), pero la pantalla de administración necesita
--    ver también los desactivados para poder reactivarlos. Se agrega la
--    columna Estado y se quita el filtro; el selector de factura filtra
--    estado=true del lado del frontend (ver ProductLineDrawer.tsx).
--
-- De paso se corrige un typo real en AgregarCabysAOpcionDeVenta
-- ("destalleCabys" en vez de "detalleCabys", columna que ni existe --
-- nunca se había llamado a este SP, quedó así desde que se escribió).
-- No se usa en el flujo nuevo (se usa ActualizarCabysEnOpcionDeVenta para
-- asignar CABYS tanto al crear como al editar), pero se deja corregido.

DROP PROCEDURE IF EXISTS `AgregarOpcionDeVenta`;
DROP PROCEDURE IF EXISTS `ObtenerOpcionesDeVentaPorCategoria`;
DROP PROCEDURE IF EXISTS `AgregarCabysAOpcionDeVenta`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `AgregarOpcionDeVenta`(`codigo` VARCHAR(5), `tipo` VARCHAR(3), `opcion` VARCHAR(200), `unidadMedida` VARCHAR(5), `categoria` INT)
BEGIN
    IF EXISTS(SELECT * FROM `tbl_opcion_venta` ov WHERE ov.codigo = codigo) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El código ya existe';
    END IF;

    IF EXISTS(SELECT * FROM `tbl_opcion_venta` ov WHERE ov.opcion = opcion AND ov.categoria = categoria) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'La opción ya existe para esta categoría';
    END IF;

    INSERT INTO `tbl_opcion_venta`(`codigo`, `tipo`, `opcion`, `unidad_medida`, `categoria`)
    VALUES (codigo, tipo, opcion, unidadMedida, categoria);

    SELECT LAST_INSERT_ID() AS IdOpcionVenta, 'Producto agregado correctamente' AS Mensaje;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerOpcionesDeVentaPorCategoria`(`IdCategoria` INT)
BEGIN
    SELECT ov.`id_opcion_venta` IdOpcionVenta, ov.`codigo`, ov.tipo, ov.`unidad_medida` unidadMedida, ov.`categoria`, ov.opcion,
           ov.`codigoCabys`, ov.`detalleCabys`, ov.`estado` Estado
    FROM `tbl_opcion_venta` ov
    WHERE ov.categoria = IdCategoria;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `AgregarCabysAOpcionDeVenta`(`idOpcionVenta` INT, `codigo` VARCHAR(13), `detalle` VARCHAR(255), OUT `msj` VARCHAR(100))
BEGIN
UPDATE tbl_opcion_venta ov
   	SET `codigoCabys`=codigo,
	detalleCabys = detalle
	WHERE ov.id_opcion_venta = idOpcionVenta;
	SET msj = 'Código CABYS agregado correctamente';
END$$

DELIMITER ;
