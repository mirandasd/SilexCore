-- Base de datos: sw_procesos
-- Motivo: SP_ObtenerReceptorXml siempre escribia <CorreoElectronico> en el XML del
-- receptor, aunque el cliente no tuviera correo (queda <CorreoElectronico></CorreoElectronico>)
-- o lo tuviera mal formado. En el esquema 4.4 de Hacienda el elemento es opcional pero,
-- si viene, debe cumplir el patron -- un valor vacio o invalido puede hacer que
-- Hacienda rechace el comprobante completo. Ahora el elemento solo se incluye cuando
-- el correo existe y tiene formato valido; si no, la factura se envia sin correo del receptor.
--
-- Solo cambia el final del SP (armado de <CorreoElectronico>); el resto queda igual.
-- La copia legada de este SP en sw_hacienda no se toca (no la usa InvoicingService).
--
-- Aplicar con:
--   mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DROP PROCEDURE IF EXISTS `SP_ObtenerReceptorXml`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `SP_ObtenerReceptorXml`(IN `idCliente` INT, OUT `receptorXml` TEXT)
BEGIN

	DECLARE vNombre VARCHAR(100);
	DECLARE vTipoId VARCHAR(10);
	DECLARE vNumeroId VARCHAR(50);
	DECLARE vProvincia VARCHAR(2);
	DECLARE vCanton VARCHAR(2);
	DECLARE vDistrito VARCHAR(2);
	DECLARE vOtrasSenas TEXT;
	DECLARE vCodigoPais VARCHAR(5);
	DECLARE vTelefono VARCHAR(20);
	DECLARE vCorreo VARCHAR(100);
	DECLARE vUbicacion TEXT;
	DECLARE vTelefonoXml TEXT;
	DECLARE vCorreoXml TEXT;

	SELECT
		c.nombre,
		ti.codigo,
		REPLACE(c.identificacion, '-', ''),
		LPAD(c.idCanton, 2, '0'),
		LPAD(c.idDistrito, 2, '0'),
		c.idProvincia,
		c.direccion,
		c.codigoPais,
		REPLACE(c.telefono, '-', ''),
		TRIM(c.correo)
	INTO
		vNombre,
		vTipoId,
		vNumeroId,
		vCanton,
		vDistrito,
		vProvincia,
		vOtrasSenas,
		vCodigoPais,
		vTelefono,
		vCorreo
	FROM sw_cliente.cliente c
	INNER JOIN sw_hacienda.tipoidentificacion ti ON c.idTipoIdentificacion = ti.id
	WHERE c.idCliente = idCliente;


	IF vProvincia IS NOT NULL AND vCanton IS NOT NULL AND vDistrito IS NOT NULL AND vOtrasSenas IS NOT NULL AND vProvincia > 0 THEN
		SET vUbicacion = CONCAT(
			'<Ubicacion>',
				'<Provincia>', vProvincia, '</Provincia>',
				'<Canton>', vCanton, '</Canton>',
				'<Distrito>', vDistrito, '</Distrito>',
				'<OtrasSenas>', vOtrasSenas, '</OtrasSenas>',
			'</Ubicacion>'
		);
	ELSE
		SET vUbicacion = '';
	END IF;

	IF vCodigoPais IS NOT NULL AND vTelefono IS NOT NULL AND vCodigoPais <> '' THEN
		SET vTelefonoXml = CONCAT(
			'<Telefono>',
				'<CodigoPais>', vCodigoPais, '</CodigoPais>',
				'<NumTelefono>', vTelefono, '</NumTelefono>',
			'</Telefono>'
		);
	ELSE
		SET vTelefonoXml = '';
	END IF;

	-- Mismo patron que valida silex-app y SilexCore.Infrastructure.Helpers.CorreoHelper.
	IF vCorreo IS NOT NULL AND vCorreo REGEXP '^[^@[:space:]]+@[^@[:space:].]+([.][^@[:space:].]+)+$' THEN
		SET vCorreoXml = CONCAT('<CorreoElectronico>', vCorreo, '</CorreoElectronico>');
	ELSE
		SET vCorreoXml = '';
	END IF;

	SELECT CONCAT(
		'<Nombre>', vNombre, '</Nombre>',
		'<Identificacion>',
			'<Tipo>', vTipoId, '</Tipo>',
			'<Numero>', vNumeroId, '</Numero>',
		'</Identificacion>',
		vUbicacion,
		vTelefonoXml,
		vCorreoXml
	)
	INTO receptorXml;

END$$

DELIMITER ;
