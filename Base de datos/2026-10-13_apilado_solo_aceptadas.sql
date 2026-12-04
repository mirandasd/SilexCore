-- Base de datos: sw_procesos
-- Motivo: ObtenerBalanceApiladoPorNegocio resta del apilado el material
-- vendido en cuanto la factura se REGISTRA (fd.estado = 1), sin verificar si
-- Hacienda la aceptó -- una factura rechazada seguía restando material para
-- siempre, y desde 2026-09-18_nota_solo_facturas_aceptadas.sql una factura
-- rechazada ni siquiera se puede anular por nota de crédito (ese camino solo
-- acepta facturas Aceptadas), así que no había forma de reintegrar el
-- material. Encontrado revisando reintentos reales de Hacienda en el
-- ambiente de pruebas (factura 2928, rechazada varias veces).
--
-- Decisión (de negocio, no solo técnica): el balance de apilado ahora solo
-- resta material de facturas con EstadoHacienda = 1 (Aceptada) -- una
-- Pendiente o Rechazada no resta nada. Esto es más limpio (el apilado nunca
-- refleja una venta que legalmente no existe) a costa de que una factura
-- recién registrada no se refleje en el apilado hasta que Hacienda la
-- confirme (normalmente segundos; puede quedar "Pendiente" más tiempo si
-- Hacienda tarda en resolver).
--
-- OJO: igual que el fix de D151 (2026-10-13_d151_solo_aceptadas.sql), esto
-- NO cambia a qué rango de fecha pertenece la venta -- sigue agrupando por
-- `f.fecha` (fecha de registro), no por la fecha en que Hacienda terminó
-- aceptando el documento.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DELIMITER $$

DROP PROCEDURE IF EXISTS `ObtenerBalanceApiladoPorNegocio`$$

CREATE PROCEDURE `ObtenerBalanceApiladoPorNegocio`(`IdEntidad` INT, `FechaInicio` DATE, `FechaFin` DATE)
BEGIN
    SELECT
        m.material Material,
        IFNULL(p.total, 0) TotalProducido,
        IFNULL(v.total, 0) TotalVendido,
        IFNULL(p.total, 0) - IFNULL(v.total, 0) Balance
    FROM (
        SELECT 'piedra_cuarta' material UNION ALL
        SELECT 'polvo_piedra' UNION ALL
        SELECT 'arena' UNION ALL
        SELECT 'lastre'
    ) m
    LEFT JOIN (
        SELECT 'piedra_cuarta' material, SUM(piedra_cuarta) total FROM tbl_material_produccion WHERE id_entidad = IdEntidad AND fecha >= FechaInicio AND fecha < FechaFin + INTERVAL 1 DAY
        UNION ALL
        SELECT 'polvo_piedra', SUM(polvo_piedra) FROM tbl_material_produccion WHERE id_entidad = IdEntidad AND fecha >= FechaInicio AND fecha < FechaFin + INTERVAL 1 DAY
        UNION ALL
        SELECT 'arena', SUM(arena) FROM tbl_material_produccion WHERE id_entidad = IdEntidad AND fecha >= FechaInicio AND fecha < FechaFin + INTERVAL 1 DAY
        UNION ALL
        SELECT 'lastre', SUM(lastre) FROM tbl_material_produccion WHERE id_entidad = IdEntidad AND fecha >= FechaInicio AND fecha < FechaFin + INTERVAL 1 DAY
    ) p ON p.material = m.material
    LEFT JOIN (
        SELECT amo.material, SUM(fd.cantidad) total
        FROM tbl_factura_detalle fd
        INNER JOIN tbl_factura f ON fd.id_factura = f.id_factura
        INNER JOIN tbl_apilado_material_opcion amo ON fd.id_opcion_venta = amo.id_opcion_venta
        -- Solo cuenta como "vendido" lo que Hacienda realmente aceptó (fila
        -- vigente del histórico, EstadoHacienda = 1) -- antes contaba
        -- cualquier factura registrada, aceptada o no.
        INNER JOIN facturacionfacturahst ffh ON ffh.IdFactura = f.id_factura AND ffh.Estado = 1 AND ffh.EstadoHacienda = 1
        WHERE f.id_entidad = IdEntidad AND f.fecha >= FechaInicio AND f.fecha < FechaFin + INTERVAL 1 DAY AND fd.estado = 1
        GROUP BY amo.material
    ) v ON v.material = m.material;
END$$

DELIMITER ;
