-- Base de datos: sw_administracion
-- Motivo: logo_archivo/fondo_archivo en tbl_entidad nunca se llenaron para
-- ningún negocio -- en el sistema PHP anterior (AntiguoSistemaReportes/
-- Facturacion/DocumentoBase.php) el nombre del logo/fondo de cada negocio
-- estaba quemado en un array indexado por posición ($logo[$idNegocio-1]),
-- nunca vivió en base de datos, así que la migración no tenía de dónde
-- traerlo.
--
-- Mapeo original (PHP, por posición -- id_entidad 1 a 6):
--   1: Quebrador_MG2.jpg / fondoMG3.jpg
--   2: Quebrador_AB3.png / fondoAB.png
--   3: Quebrador_TO.jpg  / fondoTO.jpg
--   4: Quebrador_K.jpg   / fondoK.jpg
--   5: Quebrador_K.jpg   / fondoK.jpg
--   6: Nadit.jpg         / Fondo_Nadit.jpg
--
-- Los valores de abajo usan el nombre REAL tal como existe hoy en el disco
-- (C:\xampp\htdocs\Img-Rpt), no el que asumía el PHP -- varios no coinciden
-- en mayúsculas/minúsculas (ej. PHP esperaba "fondoAB.png", el archivo real
-- es "fondoAB.PNG"; "fondoK.jpg" vs "fondok.jpg" real). En Windows no
-- importaba, pero el contenedor Docker corre sobre Linux (sí distingue
-- mayúsculas), así que un nombre con el case equivocado nunca se habría
-- encontrado aunque la columna no estuviera vacía. Para el negocio 4/5 (K)
-- se usa el .png (transparente, sin fondo propio) en vez del .jpg original
-- -- misma imagen, se ve mejor sobre la marca de agua (decisión del usuario).
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_administracion < este_archivo.sql

UPDATE tbl_entidad SET logo_archivo = 'Quebrador_MG2.jpg', fondo_archivo = 'fondoMG3.jpg'   WHERE id_entidad = 1;
UPDATE tbl_entidad SET logo_archivo = 'Quebrador_AB3.png', fondo_archivo = 'fondoAB.PNG'    WHERE id_entidad = 2;
UPDATE tbl_entidad SET logo_archivo = 'Quebrador_TO.JPG',  fondo_archivo = 'fondoTO.JPG'    WHERE id_entidad = 3;
UPDATE tbl_entidad SET logo_archivo = 'Quebrador_K.png',   fondo_archivo = 'fondok.jpg'     WHERE id_entidad = 4;
UPDATE tbl_entidad SET logo_archivo = 'Quebrador_K.png',   fondo_archivo = 'fondok.jpg'     WHERE id_entidad = 5;
UPDATE tbl_entidad SET logo_archivo = 'Nadit.jpg',         fondo_archivo = 'Fondo_Nadit.jpg' WHERE id_entidad = 6;

SELECT id_entidad, nombre_comercial, logo_archivo, fondo_archivo FROM tbl_entidad ORDER BY id_entidad;
