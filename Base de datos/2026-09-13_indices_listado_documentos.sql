-- Base de datos: sw_procesos
-- Motivo: al cargar los datos reales del cliente (2833 facturas, 210 notas,
-- 5428 recepciones, 4226 líneas de detalle) la pantalla de Facturas se volvió
-- muy lenta. Causa: ObtenerFacturasPorNegocio/ObtenerNotasPorNegocio/
-- ObtenerRecepcionPorNegocio (ver 2026-09-13_listado_documentos_monto_y_clave.sql)
-- filtran y unen por id_entidad/id_factura/IdFactura/IdNota/IdRecepcion, pero
-- NINGUNA de esas columnas tenía índice -- solo existía la PRIMARY KEY de
-- cada tabla. Cada consulta hacía un escaneo completo de tbl_factura para el
-- WHERE, y la subconsulta de Monto escaneaba tbl_factura_detalle completo
-- una vez POR CADA fila del resultado (hasta 100 escaneos completos).
--
-- Con poca data de prueba esto era imperceptible; con el volumen real del
-- cliente se vuelve el cuello de botella real de la pantalla.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

ALTER TABLE `tbl_factura` ADD INDEX IF NOT EXISTS `idx_factura_entidad_fecha` (`id_entidad`, `fecha`);
ALTER TABLE `tbl_factura_detalle` ADD INDEX IF NOT EXISTS `idx_facturadetalle_factura` (`id_factura`, `estado`);
ALTER TABLE `facturacionfacturahst` ADD INDEX IF NOT EXISTS `idx_facturahst_idfactura` (`IdFactura`, `Estado`);

ALTER TABLE `tbl_nota` ADD INDEX IF NOT EXISTS `idx_nota_factura` (`id_factura`);
ALTER TABLE `facturacionnotahst` ADD INDEX IF NOT EXISTS `idx_notahst_idnota` (`IdNota`, `Estado`);

ALTER TABLE `tbl_recepcion_documento` ADD INDEX IF NOT EXISTS `idx_recepciondoc_entidad` (`id_entidad`);
ALTER TABLE `facturacionrecepcionhst` ADD INDEX IF NOT EXISTS `idx_recepcionhst_idrecepcion` (`IdRecepcion`, `Estado`);
