-- "Agregar producto" fallaba siempre con "Ocurrió un error interno" (500):
-- MySqlException "Field 'tributa' doesn't have a default value". `tbl_opcion_venta.tributa`
-- es una bandera de impuesto del sistema PHP anterior (ver 2013-era, destinada a
-- reemplazarse por CABYS -- ningún SP ni código C# de este sistema la lee o la escribe hoy),
-- pero quedó NOT NULL sin default. `AgregarOpcionDeVenta` nunca la incluyó en el INSERT
-- desde que se escribió (2026-09-13_administracion_productos.sql), así que dar de alta
-- un producto nuevo estuvo roto desde siempre en este flujo -- no se había notado porque
-- no se había probado hasta ahora.
--
-- Se le pone default 0 a la columna (no se inserta nada por ella; queda igual de "no
-- usada" que antes, solo que ya no bloquea el INSERT). No se toca el valor de los
-- productos existentes (34 en 0, 37 en 1, 14 en 13 -- datos heredados, sin significado
-- en el sistema actual).

USE `sw_administracion`;

ALTER TABLE `tbl_opcion_venta` MODIFY COLUMN `tributa` INT(11) NOT NULL DEFAULT 0;
