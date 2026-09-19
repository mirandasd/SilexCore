-- Base de datos: sw_cliente
-- Motivo: al registrar una factura, el correo que se escribe para un cliente que ya
-- existe se descartaba (el frontend mandaba correo vacio y el backend usaba siempre
-- el guardado), asi que corregir un correo mal escrito o agregar uno faltante desde la
-- factura no cambiaba a donde llegaba la notificacion. ActualizarCliente pide TODOS
-- los campos del cliente; este SP actualiza solo el correo.
--
-- Aplicar con:
--   mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_cliente < este_archivo.sql

DROP PROCEDURE IF EXISTS `ActualizarCorreoCliente`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ActualizarCorreoCliente`(IN `pIdCliente` INT, IN `pCorreo` VARCHAR(150), OUT `msj` VARCHAR(100))
BEGIN
    UPDATE `cliente` c
    SET c.`Correo` = pCorreo
    WHERE c.`IdCliente` = pIdCliente AND (c.`Correo` IS NULL OR c.`Correo` <> pCorreo);

    SET msj = 'Proceso completado';
END$$

DELIMITER ;
