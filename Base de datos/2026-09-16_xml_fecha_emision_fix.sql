-- Base de datos: sw_procesos
-- Motivo: al intentar enviar una factura desde el stack de Docker, InvoicingService
-- devolvía "Data too long for column 'fechaEmision' at row 1". Causa: dentro de
-- SP_ObtenerFacturaXml, la variable `fechaEmision` está declarada como
-- VARCHAR(20), pero el valor que se le asigna (fecha+hora+milisegundos, ej.
-- "2026-09-16T01:40:19.000") mide 23 caracteres -- 3 de más. En la base local
-- de XAMPP nunca se notó porque su sql_mode no incluye STRICT_TRANS_TABLES (MySQL
-- trunca en silencio en vez de fallar); la base de Docker sí lo tiene activo, así
-- que ahí SIEMPRE falla en este punto -- ninguna factura se puede enviar a
-- Hacienda desde Docker con este bug.
--
-- De paso, comparando con SP_ObtenerNotaXml (que sí usa VARCHAR(30) y el
-- formato correcto), se encontraron 2 bugs más, todos de la misma familia
-- (formato de hora de 12 horas en vez de 24):
--
-- 1. SP_ObtenerFacturaXml y SP_ObtenerRecepcionXml usan "%h" (hora 01-12) en vez
--    de "%H" (hora 00-23) en el DATE_FORMAT de FechaEmision -- cualquier documento
--    emitido después del mediodía queda con la hora equivocada en el XML real
--    que se manda a Hacienda (ej. 15:30 se guarda como "03:30", indistinguible
--    de las 3:30am).
-- 2. SP_ObtenerRecepcionXml también tiene `fecha VARCHAR(20)` -- mismo riesgo de
--    overflow que Factura, en el camino de "nuevo=0" (revalidar un documento ya
--    enviado).
-- 3. SP_ObtenerNotaXml tiene el mismo "%h" en el primer SELECT (camino nuevo=0,
--    ya que en nuevo=1 se sobrescribe después con formato correcto), y además un
--    typo real en la fecha de la factura referenciada:
--    DATE_FORMAT(f.fecha, "%Y-%m-%dT%h:%H:%s.000") -- usa hora DOS VECES (12h Y
--    24h) en vez de hora:minuto:segundo, así que a <FechaEmisionIR> siempre le
--    faltan los minutos.
--
-- Investigando esto se encontró un problema MÁS GRANDE, de la misma familia
-- "funciona en Windows/XAMPP, se rompe en Linux/Docker": varias de estas SPs
-- referencian tablas de sw_hacienda con mayúsculas que no coinciden con el
-- nombre real de la tabla (todas están en minúscula: tipotarifa, codigoproducto,
-- unidadmedida, tipoimpuesto, accionnota, condicionventa, condicionimpuesto).
-- MySQL en Windows por defecto NO distingue mayúsculas en nombres de tabla
-- (lower_case_table_names=1) así que ahí "nunca falla"; MySQL en el contenedor
-- de Docker SÍ distingue (lower_case_table_names=0, confirmado), así que
-- CUALQUIER factura/nota/recepción fallaba ahí con "Table ... doesn't exist" --
-- el mismo problema de fondo que fechaEmision, solo que un paso más adelante
-- (SP_ObtenerDetalleServicioXml, que arma el detalle de líneas, se llama desde
-- las 3 SPs de arriba). Se corrigen todas las referencias de una vez.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DROP PROCEDURE IF EXISTS `SP_ObtenerFacturaXml`;
DROP PROCEDURE IF EXISTS `SP_ObtenerNotaXml`;
DROP PROCEDURE IF EXISTS `SP_ObtenerRecepcionXml`;
DROP PROCEDURE IF EXISTS `SP_ObtenerDetalleServicioXml`;

DELIMITER $$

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

	IF nuevo = 1 AND estadoEnvioActual = 1 THEN
		SET codigoSeguridad = codigoSeguridad + 1;
		SET clave = SP_ObtenerClaveDocumento(identificacionEntidad, consecutivo, codigoSeguridad);
	END IF;

	CALL SP_ObtenerEmisorXml(idEntidad, emisorXml);
	SET facturaXml = REPLACE(facturaXml, '@Emisor', emisorXml);

	CALL SP_ObtenerReceptorXml(idCliente, receptorXml);
	SET facturaXml = REPLACE(facturaXml, '@Receptor', receptorXml);

	CALL SP_ObtenerDetalleServicioXml(idDocumento, detalleServicioXml, resumenFactura);

	SET facturaXml = REPLACE(facturaXml, '@DetalleServicio', detalleServicioXml);
	SET facturaXml = REPLACE(facturaXml, '@ResumenFactura', resumenFactura);

	SET facturaXml = REPLACE(facturaXml, '@Clave', clave);
	SET facturaXml = REPLACE(facturaXml, '@ProveedorSistemas', identificacionEntidad);
	SET facturaXml = REPLACE(facturaXml, '@CodigoActividad', codigoActividad);
	SET facturaXml = REPLACE(facturaXml, '@codigoActividadReceptor', codigoActividadReceptor);
	SET facturaXml = REPLACE(facturaXml, '@NumeroConsecutivo', consecutivo);
	SET facturaXml = REPLACE(facturaXml, '@FechaEmision', fechaEmision);
	SET facturaXml = REPLACE(facturaXml, '@CondicionVenta', codigoCondicionVenta);
	IF plazoCredito IS NULL OR plazoCredito = '' THEN
		SET facturaXml = REPLACE(facturaXml, '<PlazoCredito>@PlazoCredito</PlazoCredito>', '');
	ELSE
		SET facturaXml = REPLACE(facturaXml, '@PlazoCredito', plazoCredito);
	END IF;

	SET facturaXml = REPLACE(facturaXml, '@CodigoMoneda', codigoMoneda);
	SET facturaXml = REPLACE(facturaXml, '@TipoCambio', valorMoneda);
	SET facturaXml = REPLACE(facturaXml, '@Otro', detalle);

	SELECT idEntidad, idCliente, clave, consecutivo, facturaXml documentoXml;

END$$

CREATE PROCEDURE `SP_ObtenerNotaXml`(IN `idDocumento` INT, IN `nuevo` INT)
BEGIN
	/* xml */
	DECLARE notaXml TEXT;
	DECLARE emisorXml TEXT;
	DECLARE receptorXml TEXT;
	DECLARE detalleServicioXml TEXT;
	DECLARE resumenFactura TEXT;
	/*Nota*/
	DECLARE idFactura INT;
	DECLARE fechaEmision VARCHAR(30);
	DECLARE clave VARCHAR(50);
	DECLARE consecutivo VARCHAR(20);
	DECLARE codigoReferencia VARCHAR(2);
	DECLARE razonRefencia VARCHAR(180);
	DECLARE codigoSeguridad INT;

	/* Factura */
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
		an.codigo, n.detalle, n.codigo_seguridad
	INTO idFactura, fechaEmision, clave, consecutivo, codigoReferencia, razonRefencia, codigoSeguridad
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
		SET clave = SP_ObtenerClaveDocumento(identificacionEntidad, consecutivo, codigoSeguridad);
		SET fechaEmision = DATE_FORMAT(NOW(), '%Y-%m-%dT%H:%i:%s.000');
	END IF;

	CALL SP_ObtenerEmisorXml(idEntidad, emisorXml);
	SET notaXml = REPLACE(notaXml, '@Emisor', emisorXml);

	CALL SP_ObtenerReceptorXml(idCliente, receptorXml);
	SET notaXml = REPLACE(notaXml, '@Receptor', receptorXml);

	CALL SP_ObtenerDetalleServicioXml(idFactura, detalleServicioXml, resumenFactura);
	SET notaXml = REPLACE(notaXml, '@DetalleServicio', detalleServicioXml);
	SET notaXml = REPLACE(notaXml, '@ResumenFactura', resumenFactura);
	SET notaXml = REPLACE(notaXml, '@Clave', clave);
	SET notaXml = REPLACE(notaXml, '@ProveedorSistemas', identificacionEntidad);
	SET notaXml = REPLACE(notaXml, '@CodigoActividad', codigoActividad);
	SET notaXml = REPLACE(notaXml, '@codigoActividadReceptor', codigoActividadReceptor);
	SET notaXml = REPLACE(notaXml, '@NumeroConsecutivo', consecutivo);
	SET notaXml = REPLACE(notaXml, '@FechaEmision', fechaEmision);
	SET notaXml = REPLACE(notaXml, '@CondicionVenta', codigoCondicionVenta);

	IF plazoCredito IS NULL OR plazoCredito = '' THEN
		SET notaXml = REPLACE(notaXml, '<PlazoCredito>@PlazoCredito</PlazoCredito>', '');
	ELSE
		SET notaXml = REPLACE(notaXml, '@PlazoCredito', plazoCredito);
	END IF;
	/*SET notaXml = REPLACE(notaXml, '@MedioPago', codigoMedioPago);*/
	SET notaXml = REPLACE(notaXml, '@CodigoMoneda', codigoMoneda);
	SET notaXml = REPLACE(notaXml, '@TipoCambio', valorMoneda);

	SET notaXml = CONCAT(notaXml,
		'<InformacionReferencia>
			<TipoDocIR>@TipoDoc</TipoDocIR>
			<Numero>@Numero</Numero>
			<FechaEmisionIR>@FechaEmision</FechaEmisionIR>
			<Codigo>@CodigoReferencia</Codigo>
			<Razon>@RazonReferencia</Razon>
		</InformacionReferencia>
		<Otros>
			<OtroTexto>@Otro</OtroTexto>
		</Otros>
		</NotaCreditoElectronica>');

	SET notaXml = REPLACE(notaXml, '@TipoDoc', '01');/*01 FacturaElectronica*/
	SET notaXml = REPLACE(notaXml, '@Numero', claveFactura);/*Clave factura*/
	SET notaXml = REPLACE(notaXml, '@FechaEmision', fechaEmisionFactura);/*Fecha factura*/
	SET notaXml = REPLACE(notaXml, '@CodigoReferencia', codigoReferencia);
	SET notaXml = REPLACE(notaXml, '@RazonReferencia', razonRefencia);
	SET notaXml = REPLACE(notaXml, '@Otro', detalle);

	SELECT idEntidad, idCliente, clave, notaXml documentoXml;

END$$

CREATE PROCEDURE `SP_ObtenerRecepcionXml`(IN `idDocumento` INT, IN `nuevo` INT)
BEGIN
	DECLARE recepcionXml TEXT;
	DECLARE consecutivo VARCHAR(20);
	DECLARE claveDocumento VARCHAR(50);
	DECLARE estadoRecepcion INT;
	DECLARE codigo VARCHAR(2);
	DECLARE idEntidad INT;
	DECLARE idCliente INT;
	DECLARE fecha VARCHAR(30);

	SELECT fr.`consecutivo`, rd.estado_recepcion, rd.id_entidad, rd.clave_documento, rd.id_cliente, DATE_FORMAT(fr.`fecha`, "%Y-%m-%dT%H:%i:%s.000")
	INTO consecutivo, estadoRecepcion, idEntidad, claveDocumento, idCliente, fecha
	FROM `tbl_recepcion_documento` rd
	LEFT JOIN `facturacionrecepcionhst` fr ON rd.id_recepcion_documento = fr.IdRecepcion AND fr.Estado = 1
	WHERE rd.id_recepcion_documento = idDocumento;

	IF nuevo = 1 THEN
		SET consecutivo = FN_ObtenerConsecutivo(idEntidad, 5);
		SET codigo = IF(estadoRecepcion = 1, '05', IF(estadoRecepcion = 2, '06','07'));
		SET consecutivo = REPLACE(consecutivo, '-', codigo);
		SET fecha = NOW();
	END IF;


	SELECT CONCAT('<?xml version="1.0" encoding="utf-8"?><MensajeReceptor>
		<Clave>',rd.clave_documento,'</Clave>
		<NumeroCedulaEmisor>',REPLACE(c.identificacion, '-',''),'</NumeroCedulaEmisor>
		<FechaEmisionDoc>',DATE_FORMAT(fecha, "%Y-%m-%dT%H:%i:%s.000"),'</FechaEmisionDoc>
		<Mensaje>',rd.estado_recepcion,'</Mensaje>
		<DetalleMensaje>',rd.detalle,'</DetalleMensaje>
		<MontoTotalImpuesto>',rd.impuesto,'</MontoTotalImpuesto>
		<CodigoActividad>',e.codigo_actividad,'</CodigoActividad>
		<CondicionImpuesto>',ci.codigo,'</CondicionImpuesto>
		<MontoTotalImpuestoAcreditar>',rd.impuesto_acreditar,'</MontoTotalImpuestoAcreditar>
		<MontoTotalDeGastoAplicable>',rd.gasto_aplicable,'</MontoTotalDeGastoAplicable>
		<TotalFactura>',rd.total,'</TotalFactura>
		<NumeroCedulaReceptor>',REPLACE(e.identificacion, '-',''),'</NumeroCedulaReceptor>
		<NumeroConsecutivoReceptor>', consecutivo,'</NumeroConsecutivoReceptor>
		</MensajeReceptor>')
	INTO recepcionXml
	FROM `tbl_recepcion_documento` rd
	LEFT JOIN `facturacionrecepcionhst` fr ON rd.id_recepcion_documento = fr.IdRecepcion AND fr.Estado = 1
	INNER JOIN sw_administracion.tbl_entidad e ON rd.id_entidad = e.`id_entidad`
	INNER JOIN sw_cliente.cliente c ON rd.id_cliente = c.idcliente
	INNER JOIN sw_hacienda.condicionimpuesto ci ON rd.id_condicion_impuesto = ci.id
	WHERE rd.id_recepcion_documento = idDocumento;

	SELECT idEntidad, idCliente, consecutivo, claveDocumento clave, recepcionXml documentoXml;
END$$

CREATE PROCEDURE `SP_ObtenerDetalleServicioXml`(IN `idFactura` INT, OUT `detalleServicioXml` TEXT, OUT `resumenFactura` TEXT)
BEGIN
	DECLARE lineaDetalle TEXT;
	DECLARE exoneracionXml VARCHAR(500);

	DECLARE idExoneracion INT;
	DECLARE cantidad DECIMAL(16,3) DEFAULT 0;
	DECLARE precio DECIMAL(18,5) DEFAULT 0;
	DECLARE montoTotal DECIMAL(18,5) DEFAULT 0;
	DECLARE porcentajeDescuento INT DEFAULT 0;
	DECLARE montoDescuento DECIMAL(18,5) DEFAULT 0;
	DECLARE subTotal DECIMAL(18,5) DEFAULT 0;
	DECLARE baseImponible DECIMAL(18,5) DEFAULT 0;
	DECLARE tarifaImpuesto INT DEFAULT 0;
	DECLARE montoImpuesto DECIMAL(18,5) DEFAULT 0;
	DECLARE porcentajeExoneracion INT DEFAULT 0;
	DECLARE montoExoneracion DECIMAL(18,5) DEFAULT 0;
	DECLARE tempPorcentajeImpuestoConExoneracion DECIMAL(18,5) DEFAULT 0;
	DECLARE tempGrabado DECIMAL(18,5) DEFAULT 0;
	DECLARE impuestoNeto DECIMAL(18,5) DEFAULT 0;
	DECLARE montoTotalLinea DECIMAL(18,5) DEFAULT 0;

	DECLARE totalServiciosExentos DECIMAL(18,5) DEFAULT 0;
	DECLARE totalServiciosGravados DECIMAL(18,5) DEFAULT 0;
	DECLARE totalServiciosExonerados DECIMAL(18,5) DEFAULT 0;
	DECLARE totalMercanciasExentas DECIMAL(18,5) DEFAULT 0;
	DECLARE totalMercanciasGravadas DECIMAL(18,5) DEFAULT 0;
	DECLARE totalMercanciasExoneradas DECIMAL(18,5) DEFAULT 0;
	DECLARE totalExento DECIMAL(18,5) DEFAULT 0;
	DECLARE totalGrabado DECIMAL(18,5) DEFAULT 0;
	DECLARE totalExonerado DECIMAL(18,5) DEFAULT 0;
	DECLARE totalVenta DECIMAL(18,5) DEFAULT 0;
	DECLARE totalDescuentos DECIMAL(18,5) DEFAULT 0;
	DECLARE totalVentaNeta DECIMAL(18,5) DEFAULT 0;
	DECLARE totalImpuesto DECIMAL(18,5) DEFAULT 0;
	DECLARE totalComprobante DECIMAL(18,5) DEFAULT 0;
	DECLARE totalDesgloseImpuestoCodigo VARCHAR(100) DEFAULT 0;
	DECLARE totalDesgloseImpuestoCodigoTarifa VARCHAR(100) DEFAULT 0;
	DECLARE codigoMedioPago VARCHAR(2);
	DECLARE idOpcionVenta INT;

	DECLARE contadorFila INT DEFAULT 1;
	DECLARE totalFilas INT;

	CREATE TEMPORARY TABLE detalleServicio
	(
		id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
		idDetalle INT
	);

	INSERT INTO detalleServicio(idDetalle)
	SELECT fd.id_factura_detalle
	FROM `tbl_factura_detalle` fd
	WHERE fd.`id_factura` = idFactura;
	SET totalFilas = (SELECT MAX(id) FROM detalleServicio);

	WHILE contadorFila <= totalFilas DO
		SELECT fd.`cantidad`, fd.`precio`, fd.`porcentaje_descuento`, tt.valor, fd.id_exoneracion, exo.porcentaje, fd.id_opcion_venta
		INTO cantidad, precio, porcentajeDescuento, tarifaImpuesto, idExoneracion, porcentajeExoneracion, idOpcionVenta
		FROM `tbl_factura_detalle` fd
		INNER JOIN sw_hacienda.tipotarifa tt ON fd.`id_tipo_tarifa` = tt.`id`
		LEFT JOIN tbl_exoneracion exo ON fd.id_exoneracion = exo.id_exoneracion
		WHERE fd.id_factura_detalle = (SELECT idDetalle FROM detalleServicio WHERE id = contadorFila);


		SET montoTotal = cantidad * precio;
		SET montoDescuento = IFNULL((montoTotal * porcentajeDescuento) / 100, 0);
		SET subTotal = montoTotal + montoDescuento;
		SET baseImponible = subTotal;
		SET montoImpuesto = IFNULL((subTotal * tarifaImpuesto) / 100, 0);
		SET montoExoneracion = IFNULL((subTotal * porcentajeExoneracion) / 100, 0);
		SET impuestoNeto = montoImpuesto - montoExoneracion;
		SET montoTotalLinea = subTotal + impuestoNeto;



		SELECT CONCAT('<LineaDetalle>
				<NumeroLinea>',contadorFila,'</NumeroLinea>
				<CodigoCABYS>',IF(fd.`codigo_cabys` IS NULL, ov.codigoCabys, fd.`codigo_cabys`),'</CodigoCABYS>
				<CodigoComercial>
					<Tipo>',cp.`codigo`,'</Tipo>
					<Codigo>',ov.`codigo`,'</Codigo>
				</CodigoComercial>
				<Cantidad>',cantidad,'</Cantidad>
				<UnidadMedida>',um.codigo,'</UnidadMedida>
				<Detalle>',CONCAT(ov.opcion, '', fd.`detalle`),'</Detalle>
				<PrecioUnitario>',precio,'</PrecioUnitario>
				<MontoTotal>',montoTotal,'</MontoTotal>
				<Descuento>
					<MontoDescuento>',montoDescuento,'</MontoDescuento>
					<NaturalezaDescuento>',fd.`naturaleza_descuento`,'</NaturalezaDescuento>
				</Descuento>
				<SubTotal>',subTotal,'</SubTotal>
				<BaseImponible>',baseImponible,'</BaseImponible>
				<Impuesto>
					<Codigo>',ti.codigo,'</Codigo>
					<CodigoTarifaIVA>',tt.codigo,'</CodigoTarifaIVA>
					<Tarifa>',tarifaImpuesto,'</Tarifa>
					<FactorCalculoIVA>',CONCAT('1.', tarifaImpuesto),'</FactorCalculoIVA>
					<Monto>',montoImpuesto,'</Monto>
					<Exoneracion>@Exoneracion</Exoneracion>
				</Impuesto>
				<ImpuestoAsumidoEmisorFabrica>0</ImpuestoAsumidoEmisorFabrica>
				<ImpuestoNeto>',impuestoNeto,'</ImpuestoNeto>
				<MontoTotalLinea>',montoTotalLinea,'</MontoTotalLinea>
			</LineaDetalle>')
		INTO lineaDetalle
		FROM `tbl_factura_detalle` fd
		INNER JOIN sw_administracion.tbl_opcion_venta ov ON fd.`id_opcion_venta` = ov.`id_opcion_venta`
		INNER JOIN sw_hacienda.codigoproducto cp ON fd.`id_codigo_producto` = cp.`id`
		INNER JOIN sw_hacienda.unidadmedida um ON fd.`id_unidad_medida` = um.`id`
		INNER JOIN sw_hacienda.tipoimpuesto ti ON fd.`id_tipo_impuesto` = ti.`id`
		INNER JOIN sw_hacienda.tipotarifa tt ON fd.`id_tipo_tarifa` = tt.`id`
		WHERE fd.`id_factura_detalle` = (SELECT idDetalle FROM detalleServicio WHERE id = contadorFila);

		IF montoDescuento = 0 THEN
			SET lineaDetalle = UPDATEXML(lineaDetalle, '/LineaDetalle/Descuento', '');
		END IF;

		IF idExoneracion > 0 THEN
			SET tempPorcentajeImpuestoConExoneracion = ((tarifaImpuesto - porcentajeExoneracion) * 100) / tarifaImpuesto;
			SET tempGrabado = (subTotal * tempPorcentajeImpuestoConExoneracion) / 100;
			IF idOpcionVenta = 21 THEN
				SET totalServiciosGravados = IFNULL(totalMercanciasGravadas,0) + tempGrabado;
				SET totalServiciosExonerados = IFNULL(totalMercanciasExoneradas,0) + (montoTotal - tempGrabado);
			ELSE
				SET totalMercanciasGravadas = IFNULL(totalMercanciasGravadas,0) + tempGrabado;
				SET totalMercanciasExoneradas = IFNULL(totalMercanciasExoneradas,0) + (montoTotal - tempGrabado);
			END IF;

			SELECT CONCAT('<TipoDocumentoEX1>',tde.codigo,'</TipoDocumentoEX1>
						<NumeroDocumento>',exo.numero_documento,'</NumeroDocumento>',
						IF(exo.id_tipodocumento_exoneracion in (2, 3, 6, 7, 9), CONCAT('<Articulo>',exo.Articulo,'</Articulo>'), ''),
						IF(exo.id_tipodocumento_exoneracion in (2, 3, 6, 7, 9), CONCAT('<Inciso>',exo.Inciso,'</Inciso>'), ''),
						'<NombreInstitucion>',ni.codigo,'</NombreInstitucion>
						<FechaEmisionEX>',DATE_FORMAT(exo.fecha_emision, "%Y-%m-%dT%H:%i:%s"),'</FechaEmisionEX>
						<TarifaExonerada>',porcentajeExoneracion,'</TarifaExonerada>
						<MontoExoneracion>',montoExoneracion,'</MontoExoneracion>')
			INTO exoneracionXml
			FROM tbl_exoneracion exo
			INNER JOIN sw_hacienda.exoneraciontipodocumento tde ON exo.id_tipodocumento_exoneracion = tde.id
			INNER JOIN sw_hacienda.nombreinstitucion ni ON exo.idEntidadEmisora = ni.id
			WHERE exo.id_exoneracion = idExoneracion;

			SET lineaDetalle = REPLACE(lineaDetalle, '@Exoneracion', exoneracionXml);
		ELSE
			SET lineaDetalle = UPDATEXML(lineaDetalle, '/LineaDetalle/Impuesto/Exoneracion', '');
			IF tarifaImpuesto > 0 THEN
				IF idOpcionVenta = 21 THEN
					SET totalServiciosGravados = IFNULL(totalServiciosGravados,0) + subTotal;
				ELSE
					SET totalMercanciasGravadas = IFNULL(totalMercanciasGravadas,0) + subTotal;
				END IF;
			ELSE
				IF idOpcionVenta = 21 THEN
					SET totalServiciosExentos = IFNULL(totalServiciosExentos,0) + subTotal;
				ELSE
					SET totalMercanciasExentas = IFNULL(totalMercanciasExentas,0) + subTotal;
				END IF;
			END IF;
		END IF;

		SET totalDescuentos = IFNULL(totalDescuentos,0) + montoDescuento;
		SET totalImpuesto = IFNULL(totalImpuesto,0) + impuestoNeto;
		SET detalleServicioXml = CONCAT(IFNULL(detalleServicioXml, ''), lineaDetalle);
		SET contadorFila = contadorFila + 1;
	END WHILE;

	SET totalExento = totalMercanciasExentas + totalServiciosExentos;
	SET totalGrabado = totalMercanciasGravadas + totalServiciosGravados;
	SET totalExonerado = totalMercanciasExoneradas + totalServiciosExonerados;
	SET totalVenta = totalExento + totalGrabado + totalExonerado;
	SET totalVentaNeta = totalVenta - totalDescuentos;
	SET totalComprobante = totalVentaNeta + totalImpuesto;


	SELECT GROUP_CONCAT(DISTINCT ti.codigo SEPARATOR ', '), GROUP_CONCAT(DISTINCT tt.codigo SEPARATOR ', ')
	INTO totalDesgloseImpuestoCodigo, totalDesgloseImpuestoCodigoTarifa
	FROM tbl_factura_detalle fd
	INNER JOIN sw_hacienda.tipoimpuesto ti ON fd.`id_tipo_impuesto` = ti.`id`
	INNER JOIN sw_hacienda.tipotarifa tt ON fd.`id_tipo_tarifa` = tt.`id`
	WHERE fd.id_factura = idFactura;

	SELECT mp.codigo
	INTO codigoMedioPago
	FROM `tbl_factura` f
	INNER JOIN sw_hacienda.mediopago mp ON f.id_medio_pago = mp.id
	WHERE f.id_factura = idFactura;


	SET resumenFactura = CONCAT('<CodigoTipoMoneda>
			<CodigoMoneda>@CodigoMoneda</CodigoMoneda>
			<TipoCambio>@TipoCambio</TipoCambio>
		</CodigoTipoMoneda>
		<TotalServGravados>', totalServiciosGravados, '</TotalServGravados>
		<TotalServExentos>', totalServiciosExentos, '</TotalServExentos>
		<TotalServExonerado>', totalServiciosExonerados, '</TotalServExonerado>
		<TotalMercanciasGravadas>',totalMercanciasGravadas,'</TotalMercanciasGravadas>
		<TotalMercanciasExentas>',totalMercanciasExentas,'</TotalMercanciasExentas>
		<TotalMercExonerada>',totalMercanciasExoneradas,'</TotalMercExonerada>
		<TotalGravado>',totalGrabado,'</TotalGravado>
		<TotalExento>',totalExento,'</TotalExento>
		<TotalExonerado>',totalExonerado,'</TotalExonerado>
		<TotalVenta>',totalVenta,'</TotalVenta>
		<TotalDescuentos>',totalDescuentos,'</TotalDescuentos>
		<TotalVentaNeta>',totalVentaNeta,'</TotalVentaNeta>
		<TotalDesgloseImpuesto>
			<Codigo>',totalDesgloseImpuestoCodigo,'</Codigo>
			<CodigoTarifaIVA>',totalDesgloseImpuestoCodigoTarifa,'</CodigoTarifaIVA>
			<TotalMontoImpuesto>',totalImpuesto,'</TotalMontoImpuesto>
		</TotalDesgloseImpuesto>
		<TotalImpuesto>',totalImpuesto,'</TotalImpuesto>
		<MedioPago>
			<TipoMedioPago>',codigoMedioPago,'</TipoMedioPago>
			<TotalMedioPago>',totalComprobante,'</TotalMedioPago>
		</MedioPago>
		<TotalComprobante>',totalComprobante,'</TotalComprobante>');

	DROP TABLE detalleServicio;
END$$

DELIMITER ;
