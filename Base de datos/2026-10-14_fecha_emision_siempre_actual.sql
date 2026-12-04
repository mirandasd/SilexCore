-- Base de datos: sw_procesos
-- Motivo: ayer (2026-10-13_fecha_emision_al_reenviar.sql) la Clave y
-- FechaEmision solo se regeneraban a NOW() cuando se detectaba un reenvío
-- real tras un rechazo (estadoEnvioActual = 1) -- un envío "normal" (primera
-- vez, factura Pendiente) seguía usando la fecha de REGISTRO original
-- (f.fecha), sin importar cuánto tiempo hubiera pasado desde entonces.
--
-- Encontrado en producción real: una factura registrada en la mañana pero
-- enviada varias horas después (ej. porque el primer intento falló por un
-- bug no relacionado, ver 2026-10-14_detalle_servicio_fecha_exoneracion.sql)
-- se transmitió con FechaEmision de las 9am aunque ya eran casi las 2pm.
-- Hacienda la rechazó:
--   -53, "La hora indicada en la emisión del archivo XML no coincide con la
--   hora oficial."
--
-- Decisión del usuario: la hora de emisión SIEMPRE debe ser la hora real del
-- momento en que se transmite a Hacienda, sin excepción -- no solo en
-- reintentos tras un rechazo. Se quita la condición `estadoEnvioActual = 1 OR
-- clave IS NULL` -- ahora toda vez que `nuevo = 1` (es decir, cualquier
-- transmisión real a Hacienda, nunca una simple consulta/Validar, que manda
-- nuevo = 0) se regeneran Clave y FechaEmision juntas a NOW().
--
-- Efecto: el CodigoSeguridad ahora sube en CADA envío real, no solo en
-- reintentos -- es la consecuencia esperada de que cada transmisión real
-- lleve una Clave genuinamente nueva con la fecha/hora real de ese momento.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql
-- Aplicar DESPUÉS de 2026-10-14_detalle_servicio_fecha_exoneracion.sql.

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
		f.plazo_credito, mp.codigo, m.codigo, f.moneda_valor, IF(ff.codigoSeguridad IS NULL, 0, ff.codigoSeguridad), f.id_entidad, f.id_cliente, f.detalle,
		REPLACE(e.identificacion, '-',''), f.CodigoActividad
	INTO clave, codigoActividad, consecutivo, fechaEmision, codigoCondicionVenta, plazoCredito, codigoMedioPago,
		codigoMoneda, valorMoneda, codigoSeguridad, idEntidad, idCliente, detalle, identificacionEntidad, codigoActividadReceptor
	FROM `tbl_factura` f
	LEFT JOIN `facturacionfacturahst` ff ON f.id_factura = ff.IdFactura AND ff.Estado = 1
	INNER JOIN sw_administracion.tbl_entidad e ON f.id_entidad = e.`id_entidad`
	INNER JOIN sw_hacienda.condicionventa cv ON f.id_condicion_venta = cv.id
	INNER JOIN sw_hacienda.mediopago mp ON f.id_medio_pago = mp.id
	INNER JOIN sw_hacienda.moneda m ON f.id_moneda = m.id
	WHERE f.id_factura = idDocumento;

	-- Toda transmisión real a Hacienda (nuevo = 1 -- Validar manda nuevo = 0 y
	-- nunca entra acá) regenera Clave y FechaEmision con la hora real de
	-- AHORA, sin excepción -- Hacienda exige que ambas reflejen el momento
	-- real del envío, no la fecha en que la factura se registró.
	IF nuevo = 1 THEN
		SET codigoSeguridad = codigoSeguridad + 1;
		SET clave = SP_ObtenerClaveDocumento(identificacionEntidad, consecutivo, codigoSeguridad);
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
