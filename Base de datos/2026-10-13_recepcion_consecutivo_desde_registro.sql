-- Base de datos: sw_procesos
-- Motivo: mismo bug que ya se corrigió para Factura (ver
-- 2026-09-14_clave_desde_registro.sql), encontrado probando Recepción real
-- en el ambiente de pruebas: el Consecutivo solo se generaba hasta que se
-- le daba "Enviar" -- un documento recién cargado/registrado (nunca
-- enviado) se mostraba en la lista con el Consecutivo vacío.
--
-- AgregarRecepcionDocumento ahora, además de insertar en
-- tbl_recepcion_documento, calcula el Consecutivo (mismo cálculo que ya
-- hacía SP_ObtenerRecepcionXml al enviar: FN_ObtenerConsecutivo + código de
-- mensaje 05/06/07 según Aceptado/Parcial/Rechazado) y lo guarda como fila
-- "Pendiente" en facturacionrecepcionhst, reclamando el número en
-- tbl_consecutivo de una vez (SP_ActualizarConsecutivoPorEntidadYTipo).
--
-- SP_ObtenerRecepcionXml ya no regenera el Consecutivo en CADA envío (antes
-- lo hacía siempre que `nuevo=1`, que el frontend manda siempre) -- ahora
-- solo lo regenera cuando de verdad se reintenta un documento ya enviado
-- antes (EstadoEnvio=1, reenvío tras un rechazo) o cuando es un caso legado
-- sin fila "Pendiente" (consecutivo IS NULL) -- mismo criterio exacto que
-- SP_ObtenerFacturaXml. Cuando regenera, reclama el número ahí mismo
-- (SP_ActualizarConsecutivoPorEntidadYTipo).
--
-- SP_AgregarHistoricoRecepcion ya NO reclama número (antes lo hacía SIEMPRE,
-- lo que ahora duplicaría la reclamación y dejaría huecos) -- solo persiste:
-- actualiza en sitio la fila "Pendiente" si es el primer envío real, o
-- archiva+inserta si es un reenvío tras rechazo (consecutivo ya reclamado
-- arriba), mismo patrón que SP_AgregarHistoricoFactura.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DELIMITER $$

DROP PROCEDURE IF EXISTS `AgregarRecepcionDocumento`$$

CREATE PROCEDURE `AgregarRecepcionDocumento`(IN `idEntidad` INT, IN `nombreEmisor` VARCHAR(100), IN `tipoIdentificacion` VARCHAR(3), IN `identificacion` VARCHAR(150), IN `idTipoComprobante` INT, IN `clave` VARCHAR(50), IN `impuesto` DECIMAL(18,5), IN `impuestoAcreditar` DECIMAL(18,5), IN `gastoAplicable` DECIMAL(18,5), IN `total` DECIMAL(18,5), IN `idMoneda` INT, IN `monedaValor` DECIMAL(10,2), IN `detalle` VARCHAR(80), IN `idEstadoRecepcion` INT, IN `idCondicionImpuesto` INT, OUT `msj` VARCHAR(100))
BEGIN
	DECLARE IdTipoIdentificacion INT DEFAULT 0;
	DECLARE IdCliente INT DEFAULT 0;
	DECLARE IdExistente INT DEFAULT 0;
	DECLARE nuevoIdRecepcion INT;
	DECLARE consecutivoInicial VARCHAR(20);
	DECLARE codigoMensaje VARCHAR(2);

	SET IdExistente = (SELECT rd.id_recepcion_documento FROM tbl_recepcion_documento rd
		WHERE rd.id_entidad = idEntidad AND rd.clave_documento = clave LIMIT 1);

	IF IdExistente IS NOT NULL THEN
		SET msj = CONCAT('Este documento ya fue registrado antes (recepción #', IdExistente, ').');
	ELSE
		SET IdCliente = (SELECT c.`IdCliente` FROM sw_cliente.`cliente` c WHERE REPLACE(c.Identificacion, '-', '') = identificacion LIMIT 1);

		IF IdCliente IS NULL THEN
			SET IdTipoIdentificacion = (SELECT ti.`id` FROM sw_hacienda.`tipoidentificacion` ti WHERE ti.`codigo` = tipoIdentificacion);
			INSERT INTO sw_cliente.`cliente`(`IdTipoIdentificacion`, `Identificacion`, `Nombre`)
			VALUES (IdTipoIdentificacion, identificacion, nombreEmisor);
			SET IdCliente = LAST_INSERT_ID();
		END IF;

		INSERT INTO `tbl_recepcion_documento`(`id_entidad`, `id_cliente`, `id_tipo_comprobante`, `clave_documento`, `impuesto`, `impuesto_acreditar`, `gasto_aplicable`, `total`, `id_moneda`, `moneda_valor`, `detalle`, `estado_recepcion`, `id_condicion_impuesto`)
		VALUES (idEntidad, IdCliente, idTipoComprobante, clave, impuesto, impuestoAcreditar, gastoAplicable, total, idMoneda, monedaValor, detalle, idEstadoRecepcion, idCondicionImpuesto);
		SET nuevoIdRecepcion = LAST_INSERT_ID();

		-- El Consecutivo se calcula ya desde acá (mismo cálculo que
		-- SP_ObtenerRecepcionXml usaba al enviar) y se guarda como fila
		-- "Pendiente" -- así el documento tiene su consecutivo asignado desde
		-- que se registra, no solo hasta que se envía (mismo criterio que
		-- AgregarFactura).
		SET consecutivoInicial = FN_ObtenerConsecutivo(idEntidad, 5);
		SET codigoMensaje = IF(idEstadoRecepcion = 1, '05', IF(idEstadoRecepcion = 2, '06', '07'));
		SET consecutivoInicial = REPLACE(consecutivoInicial, '-', codigoMensaje);
		CALL SP_ActualizarConsecutivoPorEntidadYTipo(idEntidad, 5);

		INSERT INTO `facturacionrecepcionhst`(`IdRecepcion`, `Fecha`, `Consecutivo`, `DocumentoXml`, `DocumentoPdf`, `DocumentoRespuesta`, `EstadoEnvio`, `EstadoHacienda`, `Estado`)
		VALUES (nuevoIdRecepcion, NOW(), consecutivoInicial, '', '', '', 0, 0, 1);

		SET msj = nuevoIdRecepcion;
		SELECT IdCliente;
	END IF;
END$$

DROP PROCEDURE IF EXISTS `SP_ObtenerRecepcionXml`$$

CREATE PROCEDURE `SP_ObtenerRecepcionXml`(IN `idDocumento` INT, IN `nuevo` INT)
BEGIN
	DECLARE recepcionXml TEXT;
	DECLARE consecutivo VARCHAR(20);
	DECLARE claveDocumento VARCHAR(50);
	DECLARE estadoRecepcion INT;
	DECLARE estadoEnvioActual INT;
	DECLARE codigo VARCHAR(2);
	DECLARE idEntidad INT;
	DECLARE idCliente INT;
	DECLARE fecha VARCHAR(30);

	SELECT fr.`consecutivo`, rd.estado_recepcion, rd.id_entidad, rd.clave_documento, rd.id_cliente, DATE_FORMAT(fr.`fecha`, "%Y-%m-%dT%H:%i:%s.000"), IF(fr.EstadoEnvio IS NULL, 0, fr.EstadoEnvio)
	INTO consecutivo, estadoRecepcion, idEntidad, claveDocumento, idCliente, fecha, estadoEnvioActual
	FROM `tbl_recepcion_documento` rd
	LEFT JOIN `facturacionrecepcionhst` fr ON rd.id_recepcion_documento = fr.IdRecepcion AND fr.Estado = 1
	WHERE rd.id_recepcion_documento = idDocumento;

	-- Se genera consecutivo nuevo solo si ya se había enviado antes (reenvío
	-- real tras un rechazo) o si el documento nunca tuvo fila "Pendiente"
	-- (legado, registrado antes de este cambio) -- mismo criterio exacto que
	-- SP_ObtenerFacturaXml. Antes se regeneraba en CADA llamada con nuevo=1
	-- (que el frontend manda siempre), descartando el consecutivo ya asignado
	-- desde el registro.
	IF nuevo = 1 AND (estadoEnvioActual = 1 OR consecutivo IS NULL) THEN
		SET consecutivo = FN_ObtenerConsecutivo(idEntidad, 5);
		SET codigo = IF(estadoRecepcion = 1, '05', IF(estadoRecepcion = 2, '06','07'));
		SET consecutivo = REPLACE(consecutivo, '-', codigo);
		SET fecha = NOW();
		-- Se reclama el número aquí mismo, apenas se calcula -- este es ahora
		-- el ÚNICO lugar donde se reclama un Consecutivo nuevo para Recepción
		-- (junto con AgregarRecepcionDocumento, para el primero); SP_AgregarHistoricoRecepcion
		-- ya no lo hace, para no reclamar dos veces el mismo número y dejar huecos.
		CALL SP_ActualizarConsecutivoPorEntidadYTipo(idEntidad, 5);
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

DROP PROCEDURE IF EXISTS `SP_AgregarHistoricoRecepcion`$$

CREATE PROCEDURE `SP_AgregarHistoricoRecepcion`(IN `idDocumento` INT, IN `Fecha` DATETIME, IN `Consecutivo` VARCHAR(20), IN `PathDocumentoXml` VARCHAR(250), IN `PathDocumentoPdf` VARCHAR(250), IN `PathDocumentoRespuesta` VARCHAR(250), IN `EstadoEnvio` INT, IN `EstadoHacienda` INT, OUT `msj` VARCHAR(100))
BEGIN
	DECLARE tieneRegistro INT DEFAULT 0;
	DECLARE estadoEnvioPrevio INT DEFAULT 0;
	DECLARE idEntidad INT DEFAULT 0;

	SELECT 1, fr.`EstadoEnvio`
	INTO tieneRegistro, estadoEnvioPrevio
	FROM `facturacionrecepcionhst` fr
	WHERE fr.IdRecepcion = idDocumento AND fr.Estado = 1;

	-- El Consecutivo nuevo (si aplicaba) ya se reclamó en SP_ObtenerRecepcionXml
	-- -- este procedimiento ya NO llama a SP_ActualizarConsecutivoPorEntidadYTipo
	-- (antes lo hacía siempre, duplicando la reclamación y dejando huecos en la
	-- numeración apenas se aplique el fix de "consecutivo desde el registro").
	IF tieneRegistro = 1 AND estadoEnvioPrevio = 1 THEN
		-- Reenvío real tras un rechazo: el Consecutivo ya es uno nuevo
		-- (calculado y reclamado en SP_ObtenerRecepcionXml) -- se archiva la
		-- fila vieja y se inserta la nueva, mismo patrón que Factura.
		UPDATE `facturacionrecepcionhst` fr
		SET `Estado` = 0
		WHERE fr.IdRecepcion = idDocumento AND fr.Estado = 1;

		INSERT INTO `facturacionrecepcionhst`(`IdRecepcion`, `Fecha`, `Consecutivo`, `DocumentoXml`, `DocumentoPdf`, `DocumentoRespuesta`, `EstadoEnvio`, `EstadoHacienda`)
		VALUES (idDocumento, Fecha, Consecutivo, PathDocumentoXml, PathDocumentoPdf, PathDocumentoRespuesta, EstadoEnvio, EstadoHacienda);
	ELSEIF tieneRegistro = 1 THEN
		-- Primer envío real de un documento que ya nació "Pendiente" (ver
		-- AgregarRecepcionDocumento) -- mismo Consecutivo de siempre, solo se
		-- completa la fila existente en vez de insertar otra.
		UPDATE `facturacionrecepcionhst` fr
		SET `Fecha` = Fecha, `DocumentoXml` = PathDocumentoXml, `DocumentoPdf` = PathDocumentoPdf,
			`DocumentoRespuesta` = PathDocumentoRespuesta, `EstadoEnvio` = EstadoEnvio, `EstadoHacienda` = EstadoHacienda
		WHERE fr.IdRecepcion = idDocumento AND fr.Estado = 1;
	ELSE
		-- Caso legado: documento registrado antes de este cambio, sin fila
		-- "Pendiente" -- SP_ObtenerRecepcionXml ya reclamó el número (rama
		-- "consecutivo IS NULL"), acá solo se inserta.
		INSERT INTO `facturacionrecepcionhst`(`IdRecepcion`, `Fecha`, `Consecutivo`, `DocumentoXml`, `DocumentoPdf`, `DocumentoRespuesta`, `EstadoEnvio`, `EstadoHacienda`)
		VALUES (idDocumento, Fecha, Consecutivo, PathDocumentoXml, PathDocumentoPdf, PathDocumentoRespuesta, EstadoEnvio, EstadoHacienda);
	END IF;

	SET msj = 'Proceso completado';
END$$

DELIMITER ;
