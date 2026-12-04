-- Base de datos: sw_procesos
-- Motivo: actualización de Hacienda (Anexos y Estructuras v4.4, Nota 9 y
-- Nota 10, bitácora de ajustes) -- cuando una factura rechazada se reenvía
-- con una Clave/consecutivo nuevo (ver 2026-10-14_factura_consecutivo_nuevo_en_reintento.sql),
-- el comprobante nuevo ahora debe incluir un bloque <InformacionReferencia>
-- apuntando a la Clave rechazada:
--   TipoDocIR = 10  "Comprobante electrónico rechazado por el Ministerio de Hacienda" (Nota 10)
--   Codigo    = 16  "Sustituye comprobante electrónico rechazado" (Nota 9)
--
-- La Clave rechazada no hay que buscarla aparte: SP_ObtenerFacturaXml ya la
-- lee al inicio (facturacionfacturahst con Estado=1, que en un reintento
-- real sigue siendo la fila rechazada -- SP_AgregarHistoricoFactura la
-- archiva con Estado=0 DESPUÉS, no la borra). Solo hace falta guardarla en
-- una variable aparte antes de que la rama de reintento la sobrescriba en
-- memoria para construir la Clave nueva.
--
-- Solo se agrega el bloque en un reintento real (estadoEnvioActual = 1,
-- la misma condición que ya reclama consecutivo nuevo) -- un primer envío
-- normal, o el caso legado sin Clave (nunca se envió nada rechazable),
-- sigue sin este bloque, igual que hoy.
--
-- Aplicar con:
--   mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql
-- Aplicar DESPUÉS de 2026-10-14_factura_consecutivo_nuevo_en_reintento.sql.

DELIMITER $$

DROP PROCEDURE IF EXISTS `SP_ObtenerFacturaXml`$$

CREATE PROCEDURE `SP_ObtenerFacturaXml`(IN `idDocumento` INT, IN `nuevo` INT)
BEGIN
	DECLARE facturaXml TEXT;
	DECLARE emisorXml TEXT;
	DECLARE receptorXml TEXT;
	DECLARE detalleServicioXml TEXT;
	DECLARE resumenFactura TEXT;
	DECLARE informacionReferenciaXml TEXT DEFAULT '';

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
	-- Clave/fecha de la fila rechazada que se está reemplazando -- se
	-- capturan ANTES de que la rama de reintento sobrescriba `clave`/
	-- `fechaEmision` en memoria con los valores nuevos.
	DECLARE claveAnterior VARCHAR(50);
	DECLARE fechaEmisionAnterior VARCHAR(30);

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
		<ResumenFactura>@ResumenFactura</ResumenFactura>';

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
			-- Solo hay una Clave rechazada real que referenciar cuando SÍ hubo
			-- un envío anterior (estadoEnvioActual = 1) -- el caso "clave IS
			-- NULL" es una factura que nunca se envió, no hay nada que citar.
			IF estadoEnvioActual = 1 THEN
				SET claveAnterior = clave;
				SET fechaEmisionAnterior = fechaEmision;
			END IF;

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

		-- Ajuste Hacienda v4.4 (Nota 9/Nota 10): el comprobante que sustituye
		-- uno rechazado debe referenciarlo -- TipoDocIR=10 "Comprobante
		-- electrónico rechazado por el Ministerio de Hacienda", Codigo=16
		-- "Sustituye comprobante electrónico rechazado".
		IF claveAnterior IS NOT NULL THEN
			SET informacionReferenciaXml = CONCAT(
				'<InformacionReferencia>',
					'<TipoDocIR>10</TipoDocIR>',
					'<Numero>', claveAnterior, '</Numero>',
					'<FechaEmisionIR>', IFNULL(fechaEmisionAnterior, ''), '</FechaEmisionIR>',
					'<Codigo>16</Codigo>',
					'<Razon>Sustituye comprobante electr&#243;nico rechazado por el Ministerio de Hacienda</Razon>',
				'</InformacionReferencia>'
			);
		END IF;
	END IF;

	CALL SP_ObtenerEmisorXml(idEntidad, emisorXml);
	SET facturaXml = REPLACE(facturaXml, '@Emisor', emisorXml);

	CALL SP_ObtenerReceptorXml(idCliente, receptorXml);
	SET facturaXml = REPLACE(facturaXml, '@Receptor', receptorXml);

	CALL SP_ObtenerDetalleServicioXml(idDocumento, detalleServicioXml, resumenFactura);

	SET facturaXml = REPLACE(facturaXml, '@DetalleServicio', IFNULL(detalleServicioXml, ''));
	SET facturaXml = REPLACE(facturaXml, '@ResumenFactura', IFNULL(resumenFactura, ''));

	-- InformacionReferencia (si aplica) va DESPUÉS de ResumenFactura y ANTES
	-- de Otros/cierre, mismo orden que exige la estructura oficial.
	SET facturaXml = CONCAT(facturaXml, informacionReferenciaXml,
		'<Otros><OtroTexto>@Otro</OtroTexto></Otros></FacturaElectronica>');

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
