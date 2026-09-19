-- Base de datos: sw_cliente
-- Motivo: al guardar cambios de un cliente en la pantalla de Clientes salio "Ocurrio un error interno".
-- La causa era ActualizarCliente: revisa que no exista OTRO cliente con el mismo tipo + identificacion y,
-- si existia, hacia SIGNAL 'El cliente ya existe' -- pero (1) corria SIEMPRE, aunque la identificacion no
-- cambiara (en Editar cliente esta bloqueada), asi que un cliente que forma parte de un par duplicado
-- preexistente no se podia editar ni para cambiar su telefono, y (2) el mensaje no decia con quien chocaba.
--
-- Cambios:
--   * ActualizarCliente solo revisa duplicados si la identificacion (comparada sin guiones ni espacios) o el
--     tipo REALMENTE cambian respecto a lo guardado.
--   * ActualizarCliente y AgregarCliente comparan la identificacion sin guiones ni espacios: "3-102-222794"
--     y "3102222794" son la misma (esa diferencia de formato fue la que dejo pasar los duplicados).
--   * El mensaje dice contra quien choca: "Ya existe otro cliente con esa identificacion: <nombre> (id N)."
--     (SIGNAL admite hasta 128 caracteres; el nombre se recorta).
-- El resto de cada SP queda igual.
--
-- Aplicar con:
--   mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 sw_cliente < este_archivo.sql

DROP PROCEDURE IF EXISTS `ActualizarCliente`;
DROP PROCEDURE IF EXISTS `AgregarCliente`;

DELIMITER $$

CREATE DEFINER=`root`@`localhost` PROCEDURE `ActualizarCliente`(`IdCliente` INT, `IdTipoIdentificacion` INT, `Identificacion` VARCHAR(20), `Nombre` VARCHAR(150), `CodigoPais` VARCHAR(3), `Telefono` VARCHAR(20), `IdProvincia` INT, `IdCanton` INT, `IdDistrito` INT, `Direccion` VARCHAR(300), `Correo` VARCHAR(150), OUT `msj` VARCHAR(100))
BEGIN
    DECLARE identificacionGuardada VARCHAR(20);
    DECLARE tipoGuardado INT;
    DECLARE otroId INT DEFAULT 0;
    DECLARE otroNombre VARCHAR(150) DEFAULT '';
    DECLARE mensaje VARCHAR(128);

    SELECT c.`Identificacion`, c.`IdTipoIdentificacion` INTO identificacionGuardada, tipoGuardado
    FROM `cliente` c WHERE c.`IdCliente` = IdCliente;

    -- Solo si la identificacion o el tipo cambian (sin contar guiones/espacios) puede haber un choque nuevo.
    IF NOT (REPLACE(REPLACE(TRIM(IFNULL(identificacionGuardada, '')), '-', ''), ' ', '') = REPLACE(REPLACE(TRIM(IFNULL(Identificacion, '')), '-', ''), ' ', '')
            AND IFNULL(tipoGuardado, -1) = IFNULL(IdTipoIdentificacion, -1)) THEN
        SELECT c.`IdCliente`, c.`Nombre` INTO otroId, otroNombre
        FROM `cliente` c
        WHERE c.`IdTipoIdentificacion` = IdTipoIdentificacion
          AND REPLACE(REPLACE(TRIM(c.`Identificacion`), '-', ''), ' ', '') = REPLACE(REPLACE(TRIM(Identificacion), '-', ''), ' ', '')
          AND c.`IdCliente` <> IdCliente
        LIMIT 1;

        IF otroId > 0 THEN
            -- MESSAGE_TEXT no admite expresiones: el mensaje se arma antes, en una variable.
            SET mensaje = CONCAT('Ya existe otro cliente con esa identificación: ', LEFT(otroNombre, 60), ' (id ', otroId, ').');
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = mensaje;
        END IF;
    END IF;

    UPDATE `cliente` c
    SET
        `IdTipoIdentificacion`=IdTipoIdentificacion,
        `Identificacion`=Identificacion,
        `Nombre`=Nombre,
        `CodigoPais`=CodigoPais,
        `Telefono`=Telefono,
        `IdProvincia`=IdProvincia,
        `IdCanton`=IdCanton,
        `IdDistrito`=IdDistrito,
        `Direccion`=Direccion,
        `Correo`=Correo
    WHERE c.idCliente = IdCliente;
    SET msj = 'Cliente actualizado correctamente';
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `AgregarCliente`(
    `IdTipoIdentificacion` INT,
    `Identificacion` VARCHAR(20),
    `Nombre` VARCHAR(150),
    `CodigoPais` VARCHAR(3),
    `Telefono` VARCHAR(20),
    `IdProvincia` INT,
    `IdCanton` INT,
    `IdDistrito` INT,
    `Direccion` VARCHAR(300),
    `Correo` VARCHAR(150)
)
BEGIN
    DECLARE otroId INT DEFAULT 0;
    DECLARE otroNombre VARCHAR(150) DEFAULT '';
    DECLARE mensaje VARCHAR(128);

    SELECT c.`IdCliente`, c.`Nombre` INTO otroId, otroNombre
    FROM `cliente` c
    WHERE c.`IdTipoIdentificacion` = IdTipoIdentificacion
      AND REPLACE(REPLACE(TRIM(c.`Identificacion`), '-', ''), ' ', '') = REPLACE(REPLACE(TRIM(Identificacion), '-', ''), ' ', '')
    LIMIT 1;

    IF otroId > 0 THEN
        SET mensaje = CONCAT('Ya existe un cliente con esa identificación: ', LEFT(otroNombre, 60), ' (id ', otroId, ').');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = mensaje;
    END IF;

    INSERT INTO `cliente`(`IdTipoIdentificacion`, `Identificacion`, `Nombre`, `CodigoPais`, `Telefono`, `IdProvincia`, `IdCanton`, `IdDistrito`, `Direccion`, `Correo`)
    VALUES (IdTipoIdentificacion, Identificacion, Nombre, CodigoPais, Telefono, IdProvincia, IdCanton, IdDistrito, Direccion, Correo);

    SELECT LAST_INSERT_ID() AS IdCliente, 'Cliente registrado correctamente' AS Mensaje;
END$$

DELIMITER ;
