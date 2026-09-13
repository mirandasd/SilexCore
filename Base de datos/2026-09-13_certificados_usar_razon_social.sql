-- Base de datos: sw_administracion
-- Motivo: el card de "Certificados de firma" mostraba nombre_comercial,
-- pero el resto de la app (selector de negocio en Home/Facturas, vía
-- /api/catalogo/negocios) ya muestra razon_social -- quedaba inconsistente
-- para negocios donde ambos difieren (ej. entidad 5: nombre_comercial
-- "KERLING S.A" -- el registrado ante Hacienda, no se toca -- pero
-- razon_social "QUEBRADORES RIO CLARO", el nombre con el que el cliente
-- quiere que se identifique el sistema).
--
-- Se deja el alias `NombreComercial` tal cual (lo consumen InvoicingService,
-- SilexCore.Api y silex-app sin más cambios de código) pero ahora selecciona
-- razon_social. nombre_comercial NO se toca en tbl_entidad: sigue siendo el
-- valor real usado para Hacienda en otros flujos (reportes, XML).
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_administracion < este_archivo.sql

DELIMITER $$

DROP PROCEDURE IF EXISTS `ObtenerCertificadosPorNegociosActivos`$$

CREATE PROCEDURE `ObtenerCertificadosPorNegociosActivos`()
BEGIN
	SELECT
		e.id_entidad IdEntidad,
		e.razon_social NombreComercial,
		c.id_certificado IdCertificado,
		c.certificado Certificado,
		c.pass Pass,
		c.ruta Ruta
	FROM tbl_entidad e
	LEFT JOIN tbl_certificado c ON c.id_entidad = e.id_entidad
	WHERE e.estado = 1
	ORDER BY e.razon_social;
END$$

DELIMITER ;
