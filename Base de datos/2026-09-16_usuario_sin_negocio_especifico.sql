-- Base de datos: sw_administracion
-- Motivo: "Agregar usuario" obligaba a elegir UN negocio al crear el usuario,
-- pero eso no refleja cómo se usa el sistema en realidad -- cualquier usuario
-- puede facturar a nombre de cualquier negocio y para cualquier cliente (el
-- selector de negocio de "Nueva factura" ya muestra todos los negocios sin
-- filtrar por el usuario logueado, así que `id_entidad` en el perfil nunca
-- restringía nada de verdad, solo obligaba a una elección sin sentido en el
-- formulario). Se quita el campo del alta: `id_entidad` pasa a ser NULL en
-- vez de obligatorio, y `AgregarUsuario` ya no lo recibe como parámetro.
--
-- Los 2 usuarios reales existentes quedan con su id_entidad actual tal cual
-- (no se toca data existente) -- este cambio solo afecta usuarios nuevos.
--
-- Aplicar con: mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_administracion < este_archivo.sql

ALTER TABLE `tbl_usuario_perfil` MODIFY COLUMN `id_entidad` INT NULL;

DROP PROCEDURE IF EXISTS `AgregarUsuario`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `AgregarUsuario`(
    `AuthUserId` VARCHAR(64),
    `NombrePersona` VARCHAR(150),
    `pEmail` VARCHAR(150),
    `Rol` VARCHAR(50),
    `Telefono` VARCHAR(20),
    `Cargo` VARCHAR(100),
    OUT `msj` VARCHAR(100)
)
BEGIN
    IF EXISTS(SELECT * FROM `tbl_usuario_perfil` WHERE `email` = pEmail) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ya existe un perfil con ese correo';
    END IF;

    INSERT INTO `tbl_usuario_perfil`(`auth_user_id`, `nombre`, `email`, `rol`, `telefono`, `cargo`)
    VALUES (AuthUserId, NombrePersona, pEmail, Rol, Telefono, Cargo);

    SET msj = 'Usuario registrado correctamente';
END$$

DELIMITER ;
