-- Base de datos: sw_procesos
-- Motivo: se podia registrar una nota de credito sobre CUALQUIER factura -- incluso una
-- que nunca se envio a Hacienda o que fue rechazada -- y sobre una factura que ya tenia
-- nota. Reglas nuevas (para notas NUEVAS; el historial no se toca):
--   1) Solo se le puede hacer nota a una factura ACEPTADA por Hacienda
--      (facturacionfacturahst vigente con EstadoEnvio = 1 y EstadoHacienda = 1).
--   2) Una factura admite una sola nota: si ya existe una en tbl_nota, no se crea otra.
--
-- Las dos validaciones viven en el SP (no solo en la pantalla) para que aplique a cualquier
-- llamada al API. La fila de la factura se bloquea con FOR UPDATE dentro de la transaccion
-- del registro: dos clics/solicitudes casi simultaneas sobre la misma factura ya no pueden
-- pasar ambas la revision "no tiene nota" y crear dos notas.
--
-- Los mensajes de `msj` caben en VARCHAR(100). Cuando no se inserta la nota, el repositorio
-- muestra este mensaje tal cual a la persona.
--
-- ObtenerFacturaPorConsecutivoParaNota agrega `tieneNota` para que la pantalla marque (y no
-- deje elegir) las facturas que ya tienen nota, junto al estado que ya devolvia.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DROP PROCEDURE IF EXISTS `AgregarNotaCredito`;
DROP PROCEDURE IF EXISTS `ObtenerFacturaPorConsecutivoParaNota`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `AgregarNotaCredito`(`idFactura` INT, `idAccion` INT, `consecutivo` VARCHAR(20), `detalle` VARCHAR(180), OUT `msj` VARCHAR(100))
BEGIN
    DECLARE existeFactura INT DEFAULT 0;
    DECLARE facturaAceptada INT DEFAULT 0;
    DECLARE notasExistentes INT DEFAULT 0;

    -- Bloquea la fila de la factura hasta el final de la transaccion.
    SELECT COUNT(*) INTO existeFactura FROM `tbl_factura` f WHERE f.`id_factura` = idFactura FOR UPDATE;

    SELECT COUNT(*) INTO facturaAceptada
    FROM `facturacionfacturahst` h
    WHERE h.`IdFactura` = idFactura AND h.`Estado` = 1 AND h.`EstadoEnvio` = 1 AND h.`EstadoHacienda` = 1;

    SELECT COUNT(*) INTO notasExistentes FROM `tbl_nota` n WHERE n.`id_factura` = idFactura;

    IF existeFactura = 0 THEN
        SET msj = CONCAT('No existe la factura #', idFactura, ' referenciada.');
    ELSEIF facturaAceptada = 0 THEN
        SET msj = 'Solo se puede hacer una nota de crédito a una factura aceptada por Hacienda.';
    ELSEIF notasExistentes > 0 THEN
        SET msj = 'Esta factura ya tiene una nota de crédito registrada.';
    ELSE
        INSERT INTO `tbl_nota`
        (
                `id_factura`, `tipo_nota`, `consecutivo`, `id_accion`, `detalle`
        )
        VALUES
        (idFactura, 3, consecutivo, idAccion, detalle);
        SET msj = LAST_INSERT_ID();

        IF idAccion = 1 THEN
            UPDATE `tbl_factura` SET `estado` = 0 WHERE `id_factura` = idFactura;
            UPDATE `tbl_factura_detalle` SET `estado` = 0 WHERE `id_factura` = idFactura;
        END IF;
    END IF;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ObtenerFacturaPorConsecutivoParaNota`(`IdEntidad` INT, `Consecutivo` VARCHAR(20))
BEGIN
	SELECT
		f.id_factura id,
		f.Consecutivo consecutivo,
		ff.Clave clave,
		c.Nombre cliente,
		DATE_FORMAT(f.fecha, '%d/%m/%Y') fecha,
		IFNULL(SUM(fd.cantidad * fd.precio * (1 + IFNULL(tt.valor, 0) / 100)), 0) monto,
		IF(ff.EstadoHacienda = 1, 'Aceptada', IF(ff.EstadoHacienda = 3, 'Rechazada', 'Pendiente')) estado,
		EXISTS(SELECT 1 FROM `tbl_nota` n WHERE n.id_factura = f.id_factura) tieneNota
	FROM `tbl_factura` f
	LEFT JOIN sw_cliente.cliente c ON f.id_cliente = c.IdCliente
	LEFT JOIN facturacionfacturahst ff ON f.id_factura = ff.IdFactura AND ff.Estado = 1
	LEFT JOIN tbl_factura_detalle fd ON f.id_factura = fd.id_factura AND fd.estado = 1
	LEFT JOIN sw_hacienda.tipotarifa tt ON fd.id_tipo_tarifa = tt.id
	WHERE f.id_entidad = IdEntidad AND f.Consecutivo LIKE CONCAT('%', Consecutivo)
	GROUP BY f.id_factura
	ORDER BY f.fecha DESC
	LIMIT 8;
END$$

DELIMITER ;
