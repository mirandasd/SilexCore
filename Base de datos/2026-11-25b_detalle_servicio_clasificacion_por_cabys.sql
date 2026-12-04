-- Base de datos: sw_procesos
-- Motivo: revisando el fix anterior (suma de servicios exonerados), se
-- encontró que la clasificación "servicio vs mercancía" para los totales del
-- XML (TotalServ.../TotalMercancias...) no se basaba en el código CABYS real
-- de la línea, sino en comparar contra un `id_opcion_venta = 21` quemado (el
-- producto "Transporte" de este negocio en particular) -- así se había
-- configurado a mano para que solo Transporte contara como servicio.
--
-- Esto es frágil: cualquier OTRO producto/servicio que se agregue después
-- (alquiler de maquinaria, consultoría, cualquier CABYS que Hacienda
-- clasifique como servicio) quedaría tratado como mercancía en el XML sin
-- que nadie lo note, igual que el bug de suma que se corrigió hoy mismo.
--
-- Regla real de Hacienda (verificada contra el catálogo CABYS completo en
-- sw_hacienda.bienesyservicios, 20,203 códigos): el PRIMER DÍGITO del
-- código CABYS de 13 dígitos determina bien vs servicio --
--   0,1,2,3,4 -> Bienes (14,438 códigos revisados, cero servicios reales;
--                las pocas menciones de "servicio" en el texto son objetos
--                físicos, ej. "vajilla para servicio de mesa")
--   5,6,7,8,9 -> Servicios (confirmado con el código real de esta factura,
--                6511900009900 = "Servicios de transporte terrestre de
--                carga, n.c.p.")
--
-- Fix: se reemplaza la comparación `idOpcionVenta = 21` por
-- `LEFT(codigoCabysLinea, 1) >= '5'` en las 2 ramas que lo usaban (con y sin
-- exoneración) -- ahora clasifica automáticamente cualquier línea según su
-- propio CABYS, sin depender de mantener a mano cuál id_opcion_venta es
-- "el" servicio. codigoCabysLinea se arma igual que ya se arma en el XML de
-- la línea: el codigo_cabys propio de tbl_factura_detalle si existe, si no
-- el de su opción de venta (tbl_opcion_venta.codigoCabys).
--
-- Aplicar con:
--   mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql
-- Aplicar DESPUÉS de 2026-11-25_detalle_servicio_suma_servicios_exonerados.sql.

DELIMITER $$

DROP PROCEDURE IF EXISTS `SP_ObtenerDetalleServicioXml`$$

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
	-- Código CABYS real de la línea (propio si existe, si no el de su opción
	-- de venta) -- su primer dígito decide servicio (5-9) vs bien (0-4),
	-- reemplaza la comparación vieja contra un id_opcion_venta quemado.
	DECLARE codigoCabysLinea VARCHAR(13);

	DECLARE contadorFila INT DEFAULT 1;
	DECLARE totalFilas INT;

	-- Por si una llamada anterior reventó a la mitad y dejó esta tabla pegada
	-- en la conexión -- antes esto no existía, y era justo lo que causaba el
	-- "Table 'detalleServicio' already exists" en el siguiente intento.
	DROP TEMPORARY TABLE IF EXISTS detalleServicio;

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
		SELECT fd.`cantidad`, fd.`precio`, fd.`porcentaje_descuento`, tt.valor, fd.id_exoneracion, exo.porcentaje, fd.id_opcion_venta,
			IF(fd.codigo_cabys IS NULL, ov.codigoCabys, fd.codigo_cabys)
		INTO cantidad, precio, porcentajeDescuento, tarifaImpuesto, idExoneracion, porcentajeExoneracion, idOpcionVenta, codigoCabysLinea
		FROM `tbl_factura_detalle` fd
		INNER JOIN sw_hacienda.tipotarifa tt ON fd.`id_tipo_tarifa` = tt.`id`
		INNER JOIN sw_administracion.tbl_opcion_venta ov ON fd.`id_opcion_venta` = ov.`id_opcion_venta`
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
			IF LEFT(codigoCabysLinea, 1) >= '5' THEN
				SET totalServiciosGravados = IFNULL(totalServiciosGravados,0) + tempGrabado;
				SET totalServiciosExonerados = IFNULL(totalServiciosExonerados,0) + (montoTotal - tempGrabado);
			ELSE
				SET totalMercanciasGravadas = IFNULL(totalMercanciasGravadas,0) + tempGrabado;
				SET totalMercanciasExoneradas = IFNULL(totalMercanciasExoneradas,0) + (montoTotal - tempGrabado);
			END IF;

			SELECT CONCAT('<TipoDocumentoEX1>',tde.codigo,'</TipoDocumentoEX1>
						<NumeroDocumento>',exo.numero_documento,'</NumeroDocumento>',
						IF(exo.id_tipodocumento_exoneracion in (2, 3, 6, 7, 9), CONCAT('<Articulo>',exo.Articulo,'</Articulo>'), ''),
						IF(exo.id_tipodocumento_exoneracion in (2, 3, 6, 7, 9), CONCAT('<Inciso>',exo.Inciso,'</Inciso>'), ''),
						'<NombreInstitucion>',ni.codigo,'</NombreInstitucion>
						<FechaEmisionEX>',IFNULL(DATE_FORMAT(NULLIF(exo.fecha_emision, ''), "%Y-%m-%dT%H:%i:%s"), DATE_FORMAT(NOW(), "%Y-%m-%dT%H:%i:%s")),'</FechaEmisionEX>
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
				IF LEFT(codigoCabysLinea, 1) >= '5' THEN
					SET totalServiciosGravados = IFNULL(totalServiciosGravados,0) + subTotal;
				ELSE
					SET totalMercanciasGravadas = IFNULL(totalMercanciasGravadas,0) + subTotal;
				END IF;
			ELSE
				IF LEFT(codigoCabysLinea, 1) >= '5' THEN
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

	DROP TEMPORARY TABLE detalleServicio;
END$$

DELIMITER ;
