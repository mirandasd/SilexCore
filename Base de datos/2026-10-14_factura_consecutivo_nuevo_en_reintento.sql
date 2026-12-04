-- Base de datos: sw_procesos
-- Motivo: encontrado en producción real reintentando una factura rechazada
-- (consecutivo 00100001010000002167): Hacienda rechaza con
--   -99, "La numeración consecutiva ... ya existe en nuestras bases de datos
--   desde el día ... en la clave ..."
-- Hacienda NO permite reenviar un documento distinto (Clave nueva) bajo el
-- MISMO número de consecutivo, ni siquiera el mismo día -- una vez que vio
-- ese consecutivo (aceptado o rechazado), ese número queda definitivamente
-- quemado. El fix de ayer/hoy (Clave+FechaEmision siempre a NOW()) no
-- alcanza: el consecutivo también tiene que ser nuevo en un reintento real.
--
-- Mismo patrón que ya tiene Recepción desde ayer
-- (2026-10-13_recepcion_consecutivo_desde_registro.sql): en un reintento
-- real (la factura ya se había enviado antes, o es un caso legado sin Clave)
-- se reclama un consecutivo nuevo con FN_ObtenerConsecutivo/
-- SP_ActualizarConsecutivoPorEntidadYTipo (tipo=1, mismo tbl_consecutivo que
-- ya usa el registro de facturas nuevas) y el CodigoSeguridad arranca otra
-- vez en 1 (es, en los hechos, un documento nuevo con número oficial nuevo).
-- Un envío normal (primera vez, consecutivo asignado al registrar) NO
-- cambia de consecutivo -- solo Clave/FechaEmision se actualizan a NOW(),
-- como ya quedó con el fix de hoy.
--
-- Efecto esperado: una factura rechazada dos veces consume dos números de
-- consecutivo (el original queda con un hueco permanente) -- es el
-- comportamiento normal/esperado en facturación electrónica real, Hacienda
-- no permite otra cosa.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql
-- Aplicar DESPUÉS de 2026-10-14_fecha_emision_siempre_actual.sql.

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
	DECLARE consecutivoNuevo VARCHAR(20);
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

	IF nuevo = 1 THEN
		-- Reintento real (ya se había enviado antes) o caso legado sin Clave:
		-- Hacienda no deja reusar el consecutivo bajo una Clave distinta, así
		-- que se reclama uno NUEVO -- es, en los hechos, un documento con
		-- número oficial nuevo, por eso el CodigoSeguridad arranca otra vez
		-- en 1 (ya no tiene sentido seguir subiendo el del consecutivo viejo).
		IF estadoEnvioActual = 1 OR clave IS NULL THEN
			SET consecutivoNuevo = FN_ObtenerConsecutivo(idEntidad, 1);
			CALL SP_ActualizarConsecutivoPorEntidadYTipo(idEntidad, 1);
			SET codigoSeguridad = 1;

			-- ObtenerFacturasPorNegocio (la lista) muestra f.Consecutivo de
			-- tbl_factura, no el del histórico -- sin este UPDATE la lista
			-- seguiría mostrando el número viejo ya quemado/rechazado. Variable
			-- con nombre distinto a la columna a propósito: en un procedimiento,
			-- si el nombre de una variable local coincide con el de una columna
			-- referenciada en la MISMA sentencia, MySQL resuelve ambigüedad a
			-- favor de la columna -- "SET consecutivo = consecutivo" hubiera sido
			-- un no-op silencioso (columna = columna), no la variable nueva.
			UPDATE tbl_factura SET consecutivo = consecutivoNuevo WHERE id_factura = idDocumento;
			SET consecutivo = consecutivoNuevo;
		ELSE
			SET codigoSeguridad = codigoSeguridad + 1;
		END IF;

		-- Clave y FechaEmision siempre a NOW() en toda transmisión real
		-- (nuevo = 1 -- Validar manda nuevo = 0 y nunca entra acá), sea
		-- primer envío o reintento con consecutivo nuevo.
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
