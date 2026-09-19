-- Base de datos: sw_cliente
-- Motivo: los clientes anteriores a la integracion con Hacienda no tienen regimen ni
-- actividades (en la copia de prueba: 1,076 de 1,116) y no habia forma de completarlos sin
-- volver a crearlos -- la factura pide una actividad comercial del cliente y sin ella no se
-- puede facturar. AgregarClienteRegimen / AgregarClienteActividad ya son idempotentes
-- (get-or-create y vinculo solo si no existe), pero solo AGREGAN: un dato viejo o una
-- actividad que Hacienda ya dio de baja se quedaba vinculado al cliente.
--
-- Este SP se llama DESPUES de agregar los datos vigentes de Hacienda y deja el cliente igual
-- que ellos:
--   * Regimen: se quitan los vinculos con cualquier otro regimen (un cliente tiene uno solo).
--     Si pRegimenCodigo viene vacio o en 0 no se toca.
--   * Actividades: se quitan las que Hacienda ya no lista y se fija `estado` (1 = activa,
--     0 = inactiva en Hacienda) segun pCodigosActivas. Si pCodigosActividades viene vacio
--     no se toca nada (una consulta que vino sin actividades no debe borrar las que hay).
-- Los codigos van separados por coma (son numericos, sin comas propias).
--
-- Aplicar con:
--   mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_cliente < este_archivo.sql

DROP PROCEDURE IF EXISTS `SincronizarDatosHaciendaCliente`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `SincronizarDatosHaciendaCliente`(IN `pIdCliente` INT, IN `pRegimenCodigo` INT, IN `pCodigosActividades` TEXT, IN `pCodigosActivas` TEXT, OUT `msj` VARCHAR(100))
BEGIN
    IF pRegimenCodigo IS NOT NULL AND pRegimenCodigo > 0 THEN
        DELETE cr FROM `clienteregimen` cr
        INNER JOIN `regimen` r ON r.`idRegimen` = cr.`idRegimen`
        WHERE cr.`idCliente` = pIdCliente AND r.`codigo` <> pRegimenCodigo;
    END IF;

    IF pCodigosActividades IS NOT NULL AND pCodigosActividades <> '' THEN
        DELETE ca FROM `clienteactividad` ca
        INNER JOIN `actividades` a ON a.`idActividad` = ca.`idActividad`
        WHERE ca.`idCliente` = pIdCliente AND FIND_IN_SET(a.`codigo`, pCodigosActividades) = 0;

        UPDATE `clienteactividad` ca
        INNER JOIN `actividades` a ON a.`idActividad` = ca.`idActividad`
        SET ca.`estado` = IF(FIND_IN_SET(a.`codigo`, IFNULL(pCodigosActivas, '')) > 0, 1, 0)
        WHERE ca.`idCliente` = pIdCliente;
    END IF;

    SET msj = 'Proceso completado';
END$$

DELIMITER ;
