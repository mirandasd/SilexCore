-- Base de datos: sw_procesos
-- Motivo: dos ajustes juntos, encontrados revisando si el fix de hoy para
-- Factura (2026-11-07_factura_referencia_rechazo_hacienda.sql) también le
-- hacía falta a Nota de crédito:
--
-- 1. Nota nunca tuvo el fix de "consecutivo nuevo en reintento" que Factura
--    recibió el 14 de octubre (2026-10-14_factura_consecutivo_nuevo_en_reintento.sql):
--    SP_ObtenerNotaXml reusaba el MISMO n.consecutivo en cada reenvío real --
--    si Hacienda rechaza una nota, reenviarla hoy fallaría otra vez con
--    "-99, numeración consecutiva ya existe", igual que le pasaba a Factura
--    antes de ese fix. Se agrega la misma lógica: en un reintento real
--    (había un envío previo) se reclama un consecutivo nuevo (tipo=3, mismo
--    código que ya usa NotaRepository.cs/TipoNotaCredito en el registro) y
--    se actualiza tbl_nota.consecutivo (ObtenerNotasPorNegocio lee de ahí,
--    no del histórico).
--
-- 2. Mismo ajuste de Hacienda v4.4 (Nota 9/10) que Factura: el comprobante
--    que sustituye uno rechazado debe referenciarlo -- TipoDocIR=10, Codigo=16.
--    La estructura permite hasta 10 bloques <InformacionReferencia> por
--    comprobante (confirmado en el XSD: "InformacionReferencia {0,10}"), así
--    que este se agrega SIN tocar el que la nota ya arma para referenciar la
--    factura que está acreditando (ese sigue igual, es un reference distinto).
--
-- Igual que Factura: la Clave/fecha rechazada no se pierde -- SP_AgregarHistoricoNota
-- ya archiva (Estado=0) cualquier fila previa en vez de borrarla, así que
-- SP_ObtenerNotaXml solo necesita guardarla en una variable aparte antes de
-- sobrescribirla en memoria.
--
-- Aplicar con:
--   mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql
-- Aplicar DESPUÉS de 2026-11-07_factura_referencia_rechazo_hacienda.sql.

DELIMITER $$

DROP PROCEDURE IF EXISTS `SP_ObtenerNotaXml`$$

CREATE PROCEDURE `SP_ObtenerNotaXml`(IN `idDocumento` INT, IN `nuevo` INT)
BEGIN
	DECLARE notaXml TEXT;
	DECLARE emisorXml TEXT;
	DECLARE receptorXml TEXT;
	DECLARE detalleServicioXml TEXT;
	DECLARE resumenFactura TEXT;
	DECLARE informacionReferenciaRechazoXml TEXT DEFAULT '';

	DECLARE idFactura INT;
	DECLARE fechaEmision VARCHAR(30);
	DECLARE clave VARCHAR(50);
	DECLARE consecutivo VARCHAR(20);
	DECLARE codigoReferencia VARCHAR(2);
	DECLARE razonRefencia VARCHAR(180);
	DECLARE codigoSeguridad INT;
	DECLARE estadoEnvioActual INT;
	DECLARE consecutivoNuevo VARCHAR(20);
	-- Clave/fecha de la nota rechazada que se está reemplazando -- se
	-- capturan ANTES de que la rama de reintento las sobrescriba en memoria.
	DECLARE claveAnterior VARCHAR(50);
	DECLARE fechaEmisionAnterior VARCHAR(30);

	DECLARE claveFactura VARCHAR(50);
	DECLARE codigoActividad VARCHAR(10);
	DECLARE codigoActividadReceptor VARCHAR(10);
	DECLARE fechaEmisionFactura VARCHAR(30);
	DECLARE codigoCondicionVenta VARCHAR(2);
	DECLARE plazoCredito VARCHAR(10);
	DECLARE codigoMedioPago VARCHAR(2);
	DECLARE codigoMoneda VARCHAR(3);
	DECLARE valorMoneda DECIMAL(10,2);
	DECLARE idEntidad INT;
	DECLARE idCliente INT;
	DECLARE detalle VARCHAR(300);
	DECLARE identificacionEntidad VARCHAR(20);

	SET notaXml = '<?xml version="1.0" encoding="utf-8"?><NotaCreditoElectronica>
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

	SELECT n.id_factura, DATE_FORMAT(fn.`fecha`, "%Y-%m-%dT%H:%i:%s.000") fecha, fn.`clave`, n.`consecutivo`,
		an.codigo, n.detalle, n.codigo_seguridad, IFNULL(fn.EstadoEnvio, 0)
	INTO idFactura, fechaEmision, clave, consecutivo, codigoReferencia, razonRefencia, codigoSeguridad, estadoEnvioActual
	FROM `tbl_nota` n
	LEFT JOIN `facturacionnotahst` fn ON n.id_nota = fn.IdNota AND fn.Estado = 1
	INNER JOIN sw_hacienda.accionnota an ON n.id_accion = an.id
	WHERE n.id_nota = idDocumento;

	SELECT ff.`clave`, e.codigo_actividad, DATE_FORMAT(f.`fecha`, "%Y-%m-%dT%H:%i:%s.000") fecha, cv.codigo,
		f.plazo_credito, mp.codigo, m.codigo, f.moneda_valor, f.id_entidad, f.id_cliente, f.detalle,
		REPLACE(e.identificacion, '-',''), f.CodigoActividad
	INTO claveFactura, codigoActividad, fechaEmisionFactura, codigoCondicionVenta, plazoCredito, codigoMedioPago,
		codigoMoneda, valorMoneda, idEntidad, idCliente, detalle, identificacionEntidad, codigoActividadReceptor
	FROM `tbl_factura` f
	INNER JOIN facturacionfacturahst ff ON f.id_factura = ff.IdFactura AND ff.Estado = 1
	INNER JOIN sw_administracion.tbl_entidad e ON f.id_entidad = e.`id_entidad`
	INNER JOIN sw_hacienda.condicionventa cv ON f.id_condicion_venta = cv.id
	INNER JOIN sw_hacienda.mediopago mp ON f.id_medio_pago = mp.id
	INNER JOIN sw_hacienda.moneda m ON f.id_moneda = m.id
	WHERE f.id_factura = idFactura;

	IF nuevo = 1 THEN
		-- Mismo criterio que Factura (2026-10-14_factura_consecutivo_nuevo_en_reintento.sql):
		-- un reintento real, o el caso sin Clave todavía, reclama consecutivo
		-- nuevo -- Hacienda no deja reusar el número bajo una Clave distinta.
		IF estadoEnvioActual = 1 OR clave IS NULL THEN
			IF estadoEnvioActual = 1 THEN
				SET claveAnterior = clave;
				SET fechaEmisionAnterior = fechaEmision;
			END IF;

			SET consecutivoNuevo = FN_ObtenerConsecutivo(idEntidad, 3);
			CALL SP_ActualizarConsecutivoPorEntidadYTipo(idEntidad, 3);
			SET codigoSeguridad = 1;

			-- ObtenerNotasPorNegocio (la lista) muestra n.Consecutivo de
			-- tbl_nota, no el del histórico -- mismo motivo que la UPDATE
			-- análoga en SP_ObtenerFacturaXml.
			UPDATE tbl_nota SET consecutivo = consecutivoNuevo WHERE id_nota = idDocumento;
			SET consecutivo = consecutivoNuevo;
		ELSE
			SET codigoSeguridad = codigoSeguridad + 1;
		END IF;

		SET clave = SP_ObtenerClaveDocumento(identificacionEntidad, consecutivo, codigoSeguridad);
		SET fechaEmision = DATE_FORMAT(NOW(), '%Y-%m-%dT%H:%i:%s.000');

		-- Ajuste Hacienda v4.4 (Nota 9/Nota 10): el comprobante que sustituye
		-- uno rechazado debe referenciarlo -- TipoDocIR=10, Codigo=16. Esto es
		-- un InformacionReferencia ADICIONAL al que la nota ya arma para
		-- referenciar la factura que acredita (la estructura permite hasta
		-- 10 de estos bloques).
		IF claveAnterior IS NOT NULL THEN
			SET informacionReferenciaRechazoXml = CONCAT(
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
	SET notaXml = REPLACE(notaXml, '@Emisor', emisorXml);

	CALL SP_ObtenerReceptorXml(idCliente, receptorXml);
	SET notaXml = REPLACE(notaXml, '@Receptor', receptorXml);

	CALL SP_ObtenerDetalleServicioXml(idFactura, detalleServicioXml, resumenFactura);
	-- Mismo criterio que 2026-10-12_factura_clave_legado_sin_pendiente.sql: en
	-- MySQL, REPLACE(cadena, buscar, NULL) devuelve NULL sin importar si el
	-- patrón existe o no -- un solo campo opcional vacío (ej. CodigoActividad
	-- del receptor, legítimamente NULL en facturas viejas) anulaba el XML
	-- completo en silencio. Nunca se había aplicado este blindaje acá.
	SET notaXml = REPLACE(notaXml, '@DetalleServicio', IFNULL(detalleServicioXml, ''));
	SET notaXml = REPLACE(notaXml, '@ResumenFactura', IFNULL(resumenFactura, ''));
	SET notaXml = REPLACE(notaXml, '@Clave', IFNULL(clave, ''));
	SET notaXml = REPLACE(notaXml, '@ProveedorSistemas', IFNULL(identificacionEntidad, ''));
	SET notaXml = REPLACE(notaXml, '@CodigoActividad', IFNULL(codigoActividad, ''));
	SET notaXml = REPLACE(notaXml, '@codigoActividadReceptor', IFNULL(codigoActividadReceptor, ''));
	SET notaXml = REPLACE(notaXml, '@NumeroConsecutivo', IFNULL(consecutivo, ''));
	SET notaXml = REPLACE(notaXml, '@FechaEmision', IFNULL(fechaEmision, ''));
	SET notaXml = REPLACE(notaXml, '@CondicionVenta', IFNULL(codigoCondicionVenta, ''));

	IF plazoCredito IS NULL OR plazoCredito = '' THEN
		SET notaXml = REPLACE(notaXml, '<PlazoCredito>@PlazoCredito</PlazoCredito>', '');
	ELSE
		SET notaXml = REPLACE(notaXml, '@PlazoCredito', plazoCredito);
	END IF;

	SET notaXml = REPLACE(notaXml, '@CodigoMoneda', IFNULL(codigoMoneda, ''));
	SET notaXml = REPLACE(notaXml, '@TipoCambio', IFNULL(valorMoneda, 0));

	-- InformacionReferencia de la factura que se acredita (ya existía) --
	-- seguida, si aplica, de la InformacionReferencia del rechazo (nueva).
	SET notaXml = CONCAT(notaXml,
		'<InformacionReferencia>
			<TipoDocIR>@TipoDoc</TipoDocIR>
			<Numero>@Numero</Numero>
			<FechaEmisionIR>@FechaEmision</FechaEmisionIR>
			<Codigo>@CodigoReferencia</Codigo>
			<Razon>@RazonReferencia</Razon>
		</InformacionReferencia>',
		informacionReferenciaRechazoXml,
		'<Otros>
			<OtroTexto>@Otro</OtroTexto>
		</Otros>
		</NotaCreditoElectronica>');

	SET notaXml = REPLACE(notaXml, '@TipoDoc', '01');
	SET notaXml = REPLACE(notaXml, '@Numero', IFNULL(claveFactura, ''));
	SET notaXml = REPLACE(notaXml, '@FechaEmision', IFNULL(fechaEmisionFactura, ''));
	SET notaXml = REPLACE(notaXml, '@CodigoReferencia', IFNULL(codigoReferencia, ''));
	SET notaXml = REPLACE(notaXml, '@RazonReferencia', IFNULL(razonRefencia, ''));
	SET notaXml = REPLACE(notaXml, '@Otro', IFNULL(detalle, ''));

	SELECT idEntidad, idCliente, clave, notaXml documentoXml;

END$$

DELIMITER ;
