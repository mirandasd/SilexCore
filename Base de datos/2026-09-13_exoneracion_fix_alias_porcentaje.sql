-- Base de datos: sw_procesos
-- Motivo: al aplicar una exoneración ya guardada de un cliente (botón
-- "Aplicar" en el paso de Exoneración de silex-app), el monto "A exonerar"
-- daba NaN. Causa real: ObtenerExoneracionPorIdCliente devolvía la columna
-- `porcentaje` con el alias `porcentajeExoneracion`, pero el DTO de C#
-- (ExoneracionResponse : ExoneracionBase) tiene la propiedad `Porcentaje`,
-- no `PorcentajeExoneracion` -- Dapper no encontraba coincidencia y dejaba
-- el valor en su default (0), serializado igual como "porcentaje": 0 en el
-- JSON. El alias equivocado venía de copiar el nombre de otro DTO distinto
-- (ExoneracionHaciendaResponse, el de la consulta EN VIVO a Hacienda, que sí
-- se llama PorcentajeExoneracion). Se corrige el alias para que coincida con
-- el DTO real que consume este SP.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_procesos < este_archivo.sql

DELIMITER $$

DROP PROCEDURE IF EXISTS `ObtenerExoneracionPorIdCliente`$$

CREATE PROCEDURE `ObtenerExoneracionPorIdCliente`(`IdCliente` INT)
BEGIN
    SELECT e.`id_exoneracion` idExoneracion, e.`numero_documento` numeroDocumento, e.`nombre_institucion` nombreInstitucion,
        e.`fecha_emision` fechaEmision, e.`porcentaje` Porcentaje, e.`tipoAutorizacion`, e.`fechaVencimiento`,
        e.`autorizacion`, e.`anno`, e.`codigoProyectoCFIA`, e.`posee_cabys` poseeCabys, e.`Articulo` articulo, e.`Inciso` inciso,
        etd.`codigo` tipoDocumentoCodigo, etd.`descripcion` tipoDocumentoDescripcion
    FROM `tbl_exoneracion` e
    LEFT JOIN sw_hacienda.exoneraciontipodocumento etd ON e.id_tipodocumento_exoneracion = etd.id
    WHERE e.`id_cliente` = IdCliente AND e.`estado` = 1 AND e.fechaVencimiento >= CURDATE();
END$$

DELIMITER ;
