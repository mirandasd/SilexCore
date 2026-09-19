-- Base de datos: sw_cliente
-- Motivo: la pantalla de Clientes muestra "Pendiente Hacienda" para CUALQUIER
-- cliente en la lista, sin importar si realmente tiene régimen guardado --
-- confirmado con un cliente real y muy usado (Compañía Palma Tica S.A, id 21)
-- que SÍ tiene régimen ("Régimen General") pero igual aparecía como
-- pendiente. La causa: `ObtenerClientes` (el SP que arma la lista) nunca
-- seleccionaba régimen -- solo las columnas planas de `cliente`. El frontend
-- usa "¿tiene régimen guardado?" como aproximación de "¿ya se verificó con
-- Hacienda?" (ver comentario en clientesService.ts), así que sin ese dato la
-- aproximación siempre daba "pendiente", para el 100% de los clientes,
-- estuvieran o no realmente verificados.
--
-- Se agrega un LEFT JOIN a clienteregimen/regimen (relación 1:1 real -- ningún
-- cliente tiene más de un régimen activo, confirmado) para traer el régimen
-- inline, sin una consulta aparte por cliente (evita N+1 sobre una lista que
-- hoy ya tiene 1115 clientes reales).
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_cliente < este_archivo.sql

DROP PROCEDURE IF EXISTS `ObtenerClientes`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerClientes`()
BEGIN
	SELECT c.`IdCliente`, c.`IdTipoIdentificacion`, c.`Identificacion`, c.`Nombre`, c.`CodigoPais`, c.`Telefono`, c.`IdProvincia`, c.`IdCanton`, c.`IdDistrito`, c.`Direccion`, c.`Correo`, c.`Estado`,
		r.`codigo` RegimenCodigo, r.`descripcion` RegimenDescripcion
	FROM `cliente` c
	LEFT JOIN `clienteregimen` cr ON cr.idCliente = c.IdCliente AND cr.estado = 1
	LEFT JOIN `regimen` r ON r.idRegimen = cr.idRegimen;
END$$

DELIMITER ;
