# Base de datos

Los stored procedures de SilexCore viven solo en la base real (MariaDB/XAMPP) —
no había ningún registro versionado de sus cambios. Esta carpeta guarda, de
ahora en adelante, cada cambio de SP/tabla como un script reaplicable.

## Convención

- Un archivo por cambio: `AAAA-MM-DD_descripcion-corta.sql`.
- Cada script debe poder ejecutarse de nuevo sin romper nada (`DROP PROCEDURE IF EXISTS`
  antes de `CREATE PROCEDURE`, `ADD COLUMN IF NOT EXISTS` cuando aplique, etc.).
- Encabezado corto explicando qué cambia y por qué (el motivo casi nunca es obvio
  leyendo el SP a secas).
- Aplicar siempre con el cliente de MySQL en `utf8mb4` explícito -- sin eso, los
  acentos se corrompen al guardarse (ya pasó una vez, ver historial del proyecto):

  ```
  mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 <base_de_datos> < script.sql
  ```

## Scripts

**Producción**: ⬜ pendiente de aplicar · ✅ ya aplicado. Todo lo marcado ⬜ solo
se ha probado en local (XAMPP) y en el stack de Docker de prueba -- ninguno se
ha aplicado todavía a la base real de producción. Marca ✅ conforme los vayas
corriendo ahí, en el mismo orden en que aparecen (algunos dependen de que el
anterior ya haya corrido, ej. los dos de certificados).

| Archivo | Base de datos | Producción | Qué hace |
|---|---|---|---|
| `2026-09-09_recepcion_rechazar_duplicados.sql` | `sw_procesos` | ⬜ | `AgregarRecepcionDocumento` rechaza una recepción si ya existe la misma clave para el mismo negocio, en vez de insertarla de nuevo. |
| `2026-09-10_certificados_por_negocio_activo.sql` | `sw_administracion` | ⬜ | Nuevo SP `ObtenerCertificadosPorNegociosActivos`: lista los negocios activos junto con su certificado (si tienen), para el estado de vencimiento en el index de silex-app. |
| `2026-09-10_certificados_agregar_actualizar.sql` | `sw_administracion` | ⬜ | Nuevo SP `AgregarActualizarCertificado`: get-or-update por negocio, para subir/reemplazar el certificado desde la interfaz de mantenimiento. |
| `2026-09-10_apilado_fix_fechas_y_anulacion.sql` | `sw_procesos` | ⬜ | Agrega `tbl_factura.estado`. `ObtenerBalanceApiladoPorNegocio` ya no trunca `FechaFin` a medianoche (perdía las ventas del día actual). `AgregarNotaCredito` revierte la venta (factura + detalle) cuando la acción es "Anular documento de referencia". `ObtenerFacturaPorConsecutivoParaNota` ya no muestra facturas anuladas. |
| `2026-09-10_consecutivo_bloqueo_concurrencia.sql` | `sw_administracion` | ⬜ | `ObtenerConsecutivoPorNegocioYTipo` agrega `FOR UPDATE` -- sin esto, dos registros casi simultáneos de factura/nota podían leer el mismo consecutivo antes de que el primero lo incrementara. Se confirmaron 10 consecutivos duplicados reales antes del fix (uno usado 3 veces); probado con 15 registros concurrentes reales después del fix, sin ninguna colisión. |
| `2026-09-10_agregar_usuario_fix_colision_email.sql` | `sw_administracion` | ⬜ | `AgregarUsuario` rechazaba SIEMPRE el registro de un usuario nuevo en cuanto ya existía al menos una fila en `tbl_usuario_perfil`: el parámetro `Email` chocaba con la columna `email` (MySQL resuelve nombres de columna/parámetro sin distinguir mayúsculas/minúsculas), así que el `WHERE email = Email` se leía como `email = email`, siempre verdadero. Renombrado a `pEmail`. |
| `2026-09-10_perfil_por_email_fix_colision.sql` | `sw_administracion` | ⬜ | Mismo bug que el anterior en `ObtenerPerfilUsuarioPorEmail`: devolvía siempre el primer usuario de la tabla (Diego) sin importar el correo logueado. Pasaba desapercibido porque hasta ahora solo existía un usuario real. Renombrado a `pEmail`. |
| `2026-09-13_listado_documentos_monto_y_clave.sql` | `sw_procesos` | ⬜ | `ObtenerFacturasPorNegocio`/`ObtenerNotasPorNegocio`/`ObtenerRecepcionPorNegocio` agregan `Monto` (calculado desde `tbl_factura_detalle` + tarifa de Hacienda; en Recepción es `rd.total` directo) y `Clave`, para que silex-app pueda mostrar la lista de documentos real en vez de datos mockeados. De paso corrige `ObtenerNotasPorNegocio`: usaba `INNER JOIN` contra el histórico de envío, así que una nota recién registrada sin enviar a Hacienda todavía no aparecía en la lista. |
| `2026-09-13_administracion_productos.sql` | `sw_administracion` | ⬜ | Habilita la administración de productos (`tbl_opcion_venta`) desde silex-app: `AgregarOpcionDeVenta` ahora devuelve el id creado (mismo patrón que `AgregarCliente`, antes solo devolvía un mensaje) y `ObtenerOpcionesDeVentaPorCategoria` agrega `Estado` y deja de filtrar solo los activos (la pantalla de administración necesita ver los inactivos para reactivarlos; el selector de "Nueva factura" filtra `estado=true` del lado del frontend). De paso corrige un typo real en `AgregarCabysAOpcionDeVenta` (`destalleCabys`, columna que no existe -- nunca se había llamado a este SP). |
| `2026-09-13_certificados_usar_razon_social.sql` | `sw_administracion` | ⬜ | `ObtenerCertificadosPorNegociosActivos` selecciona `razon_social` en vez de `nombre_comercial` (mismo alias `NombreComercial`, sin tocar código): el resto de la app (selector de negocio) ya mostraba razón social, y para negocios donde difiere de nombre_comercial (el que responde ante Hacienda, no se toca) quedaba inconsistente. |
| `2026-09-13_exoneracion_fix_alias_porcentaje.sql` | `sw_procesos` | ⬜ | `ObtenerExoneracionPorIdCliente` aliaba `porcentaje` como `porcentajeExoneracion` (nombre copiado de otro DTO distinto), pero `ExoneracionResponse` en C# tiene la propiedad `Porcentaje` -- Dapper nunca lo enlazaba y quedaba en 0. Al aplicar una exoneración ya guardada, "A exonerar" daba ₡NaN. Se corrige el alias a `Porcentaje`. |
| `2026-09-13_hacienda_tipo_documento_exoneracion_codigo.sql` | `sw_hacienda` | ⬜ | `ObtenerTipoDocumentoDeExoneracion` devolvía `id` (interno) en vez de `codigo` (el valor de 2 dígitos que `AgregarExoneracionCompleta` necesita para resolver el tipo real). silex-app solo soportaba 2 de los 12 tipos reales de exoneración codificados a mano; ahora usa el catálogo completo end-to-end. |
| `2026-09-13_indices_listado_documentos.sql` | `sw_procesos` | ⬜ | Con los datos reales del cliente (2833 facturas, 4226 líneas de detalle, 5428 recepciones) la pantalla de Facturas se volvió muy lenta (~2.8s por carga): `ObtenerFacturasPorNegocio`/`ObtenerNotasPorNegocio`/`ObtenerRecepcionPorNegocio` filtran y unen por columnas sin ningún índice (solo existía la PRIMARY KEY de cada tabla), forzando escaneos completos -- la subconsulta de `Monto` escaneaba `tbl_factura_detalle` entero una vez por cada fila del resultado. Con los índices nuevos: ~2.8s → ~0.05s (60x). |
| `2026-09-14_factura_por_id_permitir_sin_enviar.sql` | `sw_procesos` | ⬜ | `ObtenerFacturaPorId` usaba `INNER JOIN` contra `facturacionfacturahst` (historial de envío) -- una factura recién registrada sin enviar todavía no devolvía nada, así que "Ver PDF" no podía generar la vista previa. Se cambia a `LEFT JOIN` con `IFNULL(ff.fecha, f.fecha)` de respaldo, y se agrega `AND ff.Estado = 1` (esa tabla puede tener varias filas por factura, hasta 8 reales, y no filtraba la vigente). |
| `2026-09-14_detalle_factura_porcentaje_exoneracion.sql` | `sw_procesos` | ⬜ | `ObtenerDetallePorIdFactura` agrega `PorcentajeExoneracion` (`LEFT JOIN tbl_exoneracion`): el PDF de factura/nota movía el 100% del impuesto de una línea a "Exonerado" con cualquier exoneración aplicada, sin importar el porcentaje real -- con una exoneración parcial (ej. 13%) reportaba ₡0 de impuesto neto en vez del 87% restante que sí se debe. |

**Nota sobre `sw_hacienda`**: ese script vive en esta misma carpeta por consistencia
del registro, pero aplica sobre la base de catálogo de Hacienda que usa
`HaciendaCatalogService.Api`, no sobre las bases propias de SilexCore.
