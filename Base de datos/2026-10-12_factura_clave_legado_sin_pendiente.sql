-- Base de datos: sw_procesos
-- Motivo: `2026-09-14_clave_desde_registro.sql` corrige el registro de facturas
-- NUEVAS (AgregarFactura ya crea la fila "Pendiente" con su Clave desde el
-- registro), pero nunca se había aplicado a producción -- quedó en la carpeta
-- sin entrada en el README, así que se pasó por alto al migrar.
--
-- Efecto real en producción: toda factura registrada entre el corte a Docker
-- y este fix (vistas: id_factura 2910-2914 y la del sábado) quedó SIN fila en
-- facturacionfacturahst. SP_ObtenerFacturaXml solo generaba una Clave nueva
-- cuando `estadoEnvioActual = 1` (ya se había enviado antes) -- una factura sin
-- ninguna fila de historial nunca entra ahí, así que `clave` se quedaba NULL y
-- REPLACE(facturaXml, '@Clave', NULL) volvía NULL el XML completo. InvoicingService
-- lo veía como "no se encontraron registros" y el envío fallaba siempre, sin
-- ninguna pista real del motivo.
--
-- Este script agrega el caso que faltaba: si no hay Clave (`clave IS NULL`,
-- factura legada sin fila "Pendiente"), también se genera una -- igual que ya
-- hace SP_AgregarHistoricoFactura para ese mismo caso legado (ver su rama
-- ELSE). Las facturas registradas DESPUÉS de aplicar el script de septiembre
-- no necesitan esto (ya nacen con Clave), pero no estorba dejarlo.
--
-- Segundo hallazgo real (probado con la factura 2617, con detalle real):
-- `REPLACE(cadena, buscar, reemplazo)` en MySQL devuelve NULL si CUALQUIERA
-- de los 3 argumentos es NULL -- y nada en este procedimiento protegía contra
-- eso. En ese caso puntual, `f.CodigoActividad` (actividad económica del
-- receptor, campo opcional de verdad para Hacienda -- ej. un consumidor final
-- sin actividad registrada) venía NULL, y ESO SOLO anulaba el XML completo en
-- silencio, exactamente igual que la Clave. Se envuelven con IFNULL(...,'')
-- todos los valores que alimentan un REPLACE y que sí pueden venir NULL en
-- datos reales, para que un solo campo opcional faltante no tumbe todo el
-- documento.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql
-- Aplicar DESPUÉS de 2026-09-14_clave_desde_registro.sql.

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
	-- O (agregado acá) cuando la factura nunca tuvo fila "Pendiente" (legada,
	-- registrada antes de 2026-09-14_clave_desde_registro.sql): sin este OR,
	-- `clave` se queda NULL y todo el XML sale NULL.
	IF nuevo = 1 AND (estadoEnvioActual = 1 OR clave IS NULL) THEN
		SET codigoSeguridad = codigoSeguridad + 1;
		SET clave = SP_ObtenerClaveDocumento(identificacionEntidad, consecutivo, codigoSeguridad);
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
