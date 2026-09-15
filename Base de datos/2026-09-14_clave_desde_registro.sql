-- Base de datos: sw_procesos
-- Motivo: la Clave (50 dígitos, obligatoria para Hacienda) solo se calculaba y
-- guardaba al momento de ENVIAR la factura, nunca al registrarla. Una factura
-- recién creada (Pendiente, sin enviar) no tenía Clave en ningún lado -- el PDF
-- de vista previa la mostraba vacía, y si el envío fallaba por un problema del
-- sistema, no quedaba ningún registro completo de la Clave que le correspondía.
--
-- Decisión (confirmada con el usuario): la Clave se calcula y persiste desde
-- el registro, como una fila "Pendiente" en facturacionfacturahst (EstadoEnvio=0).
-- Así cualquier factura, se envíe o no, ya tiene todos sus datos completos.
-- Si Hacienda rechaza el documento, se corrige y se reenvía con un código de
-- seguridad nuevo (Clave nueva) -- eso sigue actualizando la misma lógica de
-- siempre, solo que ahora arranca desde un estado "Pendiente" real en vez de
-- no tener nada hasta el primer intento de envío.
--
-- SP_ObtenerFacturaXml / SP_AgregarHistoricoFactura se ajustan para REUSAR la
-- Clave pendiente en el primer envío real (no generar una Clave distinta a la
-- que ya se le mostró al usuario en el PDF) y solo generar una Clave nueva
-- (incrementando el código de seguridad) cuando el registro activo YA se había
-- enviado antes -- es decir, en un reenvío real después de un rechazo o error.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DELIMITER $$

DROP PROCEDURE IF EXISTS `AgregarFactura`$$

CREATE PROCEDURE `AgregarFactura`(`consecutivo` VARCHAR(20), `idEntidad` INT, `idCliente` INT, `idTipoComprobante` INT, `idCondicionVenta` INT, `plazoCredito` VARCHAR(10), `idMoneda` INT, `monedaValor` DECIMAL(10,2), `idMedioPago` INT, `pagoCliente` DECIMAL(18,5), `vueltoCliente` DECIMAL(18,5), `detalle` VARCHAR(300), `codigoActividad` VARCHAR(10), OUT `msj` VARCHAR(100))
BEGIN
	DECLARE nuevoIdFactura INT;
	DECLARE identificacionEntidad VARCHAR(20);
	DECLARE claveInicial VARCHAR(50);

	INSERT INTO `tbl_factura`(`consecutivo`, `id_entidad`, `id_cliente`, `id_tipo_comprobante`, `id_condicion_venta`, `plazo_credito`, `id_moneda`, `moneda_valor`, `id_medio_pago`, `pago_cliente`, `vuelto_cliente`, `detalle`, `codigo_seguridad`, `codigoActividad`)
	VALUES (consecutivo, idEntidad, idCliente, idTipoComprobante, idCondicionVenta, plazoCredito, idMoneda, monedaValor, idMedioPago, pagoCliente, vueltoCliente, detalle, 1, codigoActividad);
	SET nuevoIdFactura = LAST_INSERT_ID();

	-- La Clave se calcula ya desde acá (mismo cálculo que usa SP_ObtenerFacturaXml
	-- al enviar) y se guarda como un registro "Pendiente" -- así el documento
	-- tiene todos sus datos completos exista o no un envío exitoso todavía.
	SELECT REPLACE(e.identificacion, '-', '') INTO identificacionEntidad
	FROM sw_administracion.tbl_entidad e WHERE e.id_entidad = idEntidad;

	SET claveInicial = SP_ObtenerClaveDocumento(identificacionEntidad, consecutivo, 1);

	INSERT INTO `facturacionfacturahst`(`IdFactura`, `Fecha`, `Clave`, `DocumentoXml`, `DocumentoPdf`, `DocumentoRespuesta`, `EstadoEnvio`, `EstadoHacienda`, `CodigoSeguridad`, `Estado`)
	VALUES (nuevoIdFactura, NOW(), claveInicial, '', '', '', 0, 0, 1, 1);

	SET msj = nuevoIdFactura;
END$$

DROP PROCEDURE IF EXISTS `SP_ObtenerFacturaXml`$$

CREATE PROCEDURE `SP_ObtenerFacturaXml`(IN `idDocumento` INT, IN `nuevo` INT)
BEGIN
	/* xml */
	DECLARE facturaXml TEXT;
	DECLARE emisorXml TEXT;
	DECLARE receptorXml TEXT;
	DECLARE detalleServicioXml TEXT;
	DECLARE resumenFactura TEXT;
	/* Factura */
	DECLARE clave VARCHAR(50);
	DECLARE codigoActividad VARCHAR(10);
	DECLARE codigoActividadReceptor VARCHAR(10);
	DECLARE consecutivo VARCHAR(20);
	DECLARE fechaEmision VARCHAR(20);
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
	/*<MedioPago>@MedioPago</MedioPago>*/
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

	SELECT ff.`clave`, e.codigo_actividad, f.consecutivo, CONCAT(DATE_FORMAT(f.`fecha`, "%Y-%m-%dT%h:%i:%s"), '.000') fecha, cv.codigo,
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

	-- Solo se genera una Clave NUEVA (incrementando el código de seguridad) si
	-- el registro activo ya se había enviado antes (reenvío real después de un
	-- rechazo/error) -- el primer envío real reusa la Clave "Pendiente" que ya
	-- se calculó y se le mostró al usuario desde el registro, en vez de generar
	-- una distinta.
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

DROP PROCEDURE IF EXISTS `SP_AgregarHistoricoFactura`$$

CREATE PROCEDURE `SP_AgregarHistoricoFactura`(IN `idDocumento` INT, IN `Fecha` DATETIME, IN `Clave` VARCHAR(50), IN `PathDocumentoXml` VARCHAR(250), IN `PathDocumentoPdf` VARCHAR(250), IN `PathDocumentoRespuesta` VARCHAR(250), IN `EstadoEnvio` INT, IN `EstadoHacienda` INT, OUT `msj` VARCHAR(100))
BEGIN
	DECLARE CodigoSeguridad INT DEFAULT 0;
	DECLARE estadoEnvioPrevio INT DEFAULT 0;

	SELECT ff.`CodigoSeguridad`, ff.`EstadoEnvio`
	INTO CodigoSeguridad, estadoEnvioPrevio
	FROM `facturacionfacturahst` ff
	WHERE ff.IdFactura = idDocumento AND ff.Estado = 1;

	IF CodigoSeguridad > 0 AND estadoEnvioPrevio = 1 THEN
		-- Ya se había enviado antes (reenvío real después de un rechazo/error):
		-- se conserva como historial y se agrega una fila nueva con Clave nueva.
		SET CodigoSeguridad = CodigoSeguridad + 1;
		UPDATE `facturacionfacturahst` ff
		SET `Estado` = 0
		WHERE ff.IdFactura = idDocumento AND ff.Estado = 1;

		INSERT INTO `facturacionfacturahst`(`IdFactura`, `Fecha`, `Clave`, `DocumentoXml`, `DocumentoPdf`, `DocumentoRespuesta`, `EstadoEnvio`, `EstadoHacienda`, `CodigoSeguridad`)
		VALUES (idDocumento, Fecha, Clave, PathDocumentoXml, PathDocumentoPdf, PathDocumentoRespuesta, EstadoEnvio, EstadoHacienda, CodigoSeguridad);
	ELSEIF CodigoSeguridad > 0 THEN
		-- Primer envío real: ya existía la fila "Pendiente" creada al registrar
		-- la factura (AgregarFactura) -- se actualiza esa misma fila en vez de
		-- crear una nueva, para no generar una Clave distinta a la que ya se le
		-- mostró al usuario en el PDF antes de enviar.
		UPDATE `facturacionfacturahst` ff
		SET `Fecha` = Fecha, `DocumentoXml` = PathDocumentoXml, `DocumentoPdf` = PathDocumentoPdf,
			`DocumentoRespuesta` = PathDocumentoRespuesta, `EstadoEnvio` = EstadoEnvio, `EstadoHacienda` = EstadoHacienda
		WHERE ff.IdFactura = idDocumento AND ff.Estado = 1;
	ELSE
		-- Caso legado: una factura registrada antes de este cambio, sin fila
		-- "Pendiente" todavía -- se comporta como siempre.
		SET CodigoSeguridad = 1;
		INSERT INTO `facturacionfacturahst`(`IdFactura`, `Fecha`, `Clave`, `DocumentoXml`, `DocumentoPdf`, `DocumentoRespuesta`, `EstadoEnvio`, `EstadoHacienda`, `CodigoSeguridad`)
		VALUES (idDocumento, Fecha, Clave, PathDocumentoXml, PathDocumentoPdf, PathDocumentoRespuesta, EstadoEnvio, EstadoHacienda, CodigoSeguridad);
	END IF;

	SET msj = 'Proceso completado';
END$$

DELIMITER ;
