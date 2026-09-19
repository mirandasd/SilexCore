-- Base de datos: sw_cliente
-- Motivo: 314 de 1,116 clientes (28%) estan guardados con la identificacion en el formato
-- antiguo con guiones ("3-102-222794", "1-0234-0567"); Hacienda y el resto del sistema usan
-- solo digitos. ObtenerClientePorNombreOIdentificacion comparaba con `Identificacion LIKE 'dato%'`,
-- asi que escribir la cedula en digitos ("3102222794") no encontraba al cliente guardado con
-- guiones -- y la pantalla de facturacion, al no hallar nada, ofrecia crearlo de nuevo desde
-- Hacienda (cliente duplicado).
--
-- Ahora, si lo que se busca son solo digitos (con o sin guiones/espacios), se compara tambien contra
-- la identificacion sin guiones ni espacios. La busqueda por nombre y por prefijo tal cual no cambia.
-- Los datos guardados NO se modifican (SP_ObtenerReceptorXml ya quita los guiones para el XML).
--
-- Aplicar con:
--   mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_cliente < este_archivo.sql

DROP PROCEDURE IF EXISTS `ObtenerClientePorNombreOIdentificacion`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerClientePorNombreOIdentificacion`(`dato` VARCHAR(150))
BEGIN
	DECLARE datoDigitos VARCHAR(150);
	SET datoDigitos = REPLACE(REPLACE(TRIM(dato), '-', ''), ' ', '');

	SELECT c.`IdCliente`, c.`IdTipoIdentificacion`, c.`Identificacion`, c.`Nombre`, c.`CodigoPais`, c.`Telefono`, c.`IdProvincia`, c.`IdCanton`, c.`IdDistrito`, c.`Direccion`, c.`Correo`, c.`Estado`
	FROM `cliente` c
	WHERE c.`Nombre` LIKE CONCAT(dato, '%')
	   OR c.`Identificacion` LIKE CONCAT(dato, '%')
	   OR (datoDigitos <> '' AND datoDigitos REGEXP '^[0-9]+$'
	       AND REPLACE(REPLACE(c.`Identificacion`, '-', ''), ' ', '') LIKE CONCAT(datoDigitos, '%'));
END$$

DELIMITER ;
