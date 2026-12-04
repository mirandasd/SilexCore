-- Base de datos: sw_procesos
-- Motivo: al reenviar una factura que Hacienda rechazó (o que quedó "Pendiente"
-- varios días), SP_ObtenerFacturaXml regenera la Clave numérica cuando
-- nuevo=1 -- y SP_ObtenerClaveDocumento siempre usa NOW() para el componente de
-- fecha de esa Clave (ver su definición: `DATE_FORMAT(NOW(), '%d%m%y')`).
-- Pero `FechaEmision` del XML se seguía leyendo de `f.fecha` (la fecha en que
-- la factura se REGISTRÓ originalmente, nunca de cuándo se reenvía), así que
-- una factura registrada hace varios días y reenviada hoy terminaba con una
-- Clave fechada HOY y un FechaEmision fechado DÍAS ATRÁS.
--
-- Hacienda exige que ambas coincidan y rechaza si no:
--   -405, "La fecha de la clave numérica no concuerda con el campo Fecha
--   Emisión del comprobante"
-- (confirmado real con la factura 2928 en el ambiente de pruebas: registrada
-- el 19/09, reenviada el 12/10, Clave con fecha 12/10 y FechaEmision con
-- fecha 19/09).
--
-- Fix: cuando se regenera la Clave (mismo IF que ya decide eso), FechaEmision
-- se recalcula también a NOW() en vez de usar la fecha de registro original.
-- Una factura que se envía por primera vez el mismo día que se registra
-- (el caso normal) no cambia de comportamiento -- NOW() y f.fecha son
-- prácticamente el mismo instante en ese caso.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql
-- Aplicar DESPUÉS de 2026-10-12_factura_clave_legado_sin_pendiente.sql.

DELIMITER $$

DROP PROCEDURE IF EXISTS `SP_ObtenerFacturaXml`$$

CREATE PROCEDURE `SP_ObtenerFacturaXml`(IN `idDocumento` INT, IN `nuevo` INT)
BEGIN
	DECLARE facturaXml TEXT;
	DECLARE emisorXml TEXT;
	DECLARE receptorXml TEXT;
	DECLARE detalleServicioXml TEXT;
	DECLARE resumenFactura TEXT;

	DECLARE clave VARCHAR(50);
	DECLARE codigoActividad VARCHAR(10);
	DECLARE codigoActividadReceptor VARCHAR(10);
	DECLARE consecutivo VARCHAR(20);
	DECLARE fechaEmision VARCHAR(30);
	DECLARE codigoCondicionVenta VARCHAR(2);
	DECLARE plazoCredito VARCHAR(10);
	DECLARE codigoMedioPago VARCHAR(2);
	DECLARE codigoMoneda VARCHAR(3);
	DECLARE valorMoneda DECIMAL(10,2);
	DECLARE codigoSeguridad INT;
	DECLARE estadoEnvioActual INT;
	DECLARE idEntidad INT;
	DECLARE idCliente INT;
	DECLARE detalle VARCHAR(300);
	DECLARE identificacionEntidad VARCHAR(20);

	SET facturaXml = '<?xml version="1.0" encoding="utf-8"?><FacturaElectronica>
		<Clave>@Clave</Clave>
		<ProveedorSistemas>@ProveedorSistemas</ProveedorSistemas>
		<CodigoActividadEmisor>@CodigoActividad</CodigoActividadEmisor>
		<CodigoActividadReceptor>@codigoActividadReceptor</CodigoActividadReceptor>
		<NumeroConsecutivo>@NumeroConsecutivo</NumeroConsecutivo>
		<FechaEmision>@FechaEmision</FechaEmision>
		<Emisor>@Emisor</Emisor>
		<Receptor>@Receptor</Receptor>
		<CondicionVenta>@CondicionVenta</CondicionVenta>
		<PlazoCredito>@PlazoCredito</PlazoCredito>
		<DetalleServicio>@DetalleServicio</DetalleServicio>
		<ResumenFactura>@ResumenFactura</ResumenFactura>
		<Otros>
			<OtroTexto>@Otro</OtroTexto>
		</Otros>
		</FacturaElectronica>';

	SELECT ff.`clave`, e.codigo_actividad, f.consecutivo, CONCAT(DATE_FORMAT(f.`fecha`, "%Y-%m-%dT%H:%i:%s"), '.000') fecha, cv.codigo,
		f.plazo_credito, mp.codigo, m.codigo, f.moneda_valor, IF(ff.codigoSeguridad IS NULL, 0, ff.codigoSeguridad), IF(ff.EstadoEnvio IS NULL, 0, ff.EstadoEnvio), f.id_entidad, f.id_cliente, f.detalle,
		REPLACE(e.identificacion, '-',''), f.CodigoActividad
	INTO clave, codigoActividad, consecutivo, fechaEmision, codigoCondicionVenta, plazoCredito, codigoMedioPago,
		codigoMoneda, valorMoneda, codigoSeguridad, estadoEnvioActual, idEntidad, idCliente, detalle, identificacionEntidad, codigoActividadReceptor
	FROM `tbl_factura` f
	LEFT JOIN `facturacionfacturahst` ff ON f.id_factura = ff.IdFactura AND ff.Estado = 1
	INNER JOIN sw_administracion.tbl_entidad e ON f.id_entidad = e.`id_entidad`
	INNER JOIN sw_hacienda.condicionventa cv ON f.id_condicion_venta = cv.id
	INNER JOIN sw_hacienda.mediopago mp ON f.id_medio_pago = mp.id
	INNER JOIN sw_hacienda.moneda m ON f.id_moneda = m.id
	WHERE f.id_factura = idDocumento;

	-- Se genera Clave nueva cuando ya se había enviado antes (reenvío real) --
	-- O (agregado en 2026-10-12) cuando la factura nunca tuvo fila "Pendiente"
	-- (legada, registrada antes de 2026-09-14_clave_desde_registro.sql).
	IF nuevo = 1 AND (estadoEnvioActual = 1 OR clave IS NULL) THEN
		SET codigoSeguridad = codigoSeguridad + 1;
		SET clave = SP_ObtenerClaveDocumento(identificacionEntidad, consecutivo, codigoSeguridad);

		-- La Clave que se acaba de generar lleva la fecha de HOY (NOW(), ver
		-- SP_ObtenerClaveDocumento) -- FechaEmision tiene que quedar en el mismo
		-- día o Hacienda rechaza con -405. Se recalcula acá en vez de dejar la
		-- fecha de registro original (f.fecha, leída arriba).
		SET fechaEmision = CONCAT(DATE_FORMAT(NOW(), "%Y-%m-%dT%H:%i:%s"), '.000');
	END IF;

	CALL SP_ObtenerEmisorXml(idEntidad, emisorXml);
	SET facturaXml = REPLACE(facturaXml, '@Emisor', emisorXml);

	CALL SP_ObtenerReceptorXml(idCliente, receptorXml);
	SET facturaXml = REPLACE(facturaXml, '@Receptor', receptorXml);

	CALL SP_ObtenerDetalleServicioXml(idDocumento, detalleServicioXml, resumenFactura);

	SET facturaXml = REPLACE(facturaXml, '@DetalleServicio', IFNULL(detalleServicioXml, ''));
	SET facturaXml = REPLACE(facturaXml, '@ResumenFactura', IFNULL(resumenFactura, ''));

	SET facturaXml = REPLACE(facturaXml, '@Clave', IFNULL(clave, ''));
	SET facturaXml = REPLACE(facturaXml, '@ProveedorSistemas', IFNULL(identificacionEntidad, ''));
	SET facturaXml = REPLACE(facturaXml, '@CodigoActividad', IFNULL(codigoActividad, ''));
	SET facturaXml = REPLACE(facturaXml, '@codigoActividadReceptor', IFNULL(codigoActividadReceptor, ''));
	SET facturaXml = REPLACE(facturaXml, '@NumeroConsecutivo', IFNULL(consecutivo, ''));
	SET facturaXml = REPLACE(facturaXml, '@FechaEmision', IFNULL(fechaEmision, ''));
	SET facturaXml = REPLACE(facturaXml, '@CondicionVenta', IFNULL(codigoCondicionVenta, ''));
	IF plazoCredito IS NULL OR plazoCredito = '' THEN
		SET facturaXml = REPLACE(facturaXml, '<PlazoCredito>@PlazoCredito</PlazoCredito>', '');
	ELSE
		SET facturaXml = REPLACE(facturaXml, '@PlazoCredito', plazoCredito);
	END IF;

	SET facturaXml = REPLACE(facturaXml, '@CodigoMoneda', IFNULL(codigoMoneda, ''));
	SET facturaXml = REPLACE(facturaXml, '@TipoCambio', IFNULL(valorMoneda, 0));
	SET facturaXml = REPLACE(facturaXml, '@Otro', IFNULL(detalle, ''));

	SELECT idEntidad, idCliente, clave, consecutivo, facturaXml documentoXml;

END$$

DELIMITER ;
