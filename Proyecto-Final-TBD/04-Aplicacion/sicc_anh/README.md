# SICC · ANH Bolivia — Interfaz del Sistema Integrado de Control de Combustibles

Interfaz web (Streamlit + ECharts + `oracledb`) del proyecto **"Diseño, implementación y administración de un sistema inteligente para el control y análisis del abastecimiento de combustibles en Bolivia"** (Taller de Base de Datos, UMSS).

## Principio de diseño: la lógica está en PL/SQL

La interfaz **no calcula cupos, precios, alertas ni permisos**. Solo captura datos, llama a procedimientos de Oracle y muestra lo que devuelven.

| Qué | Dónde se ejecuta |
| :-- | :-- |
| Cupo por bloque, precio subvencionado/internacional, bidón, alertas, auditoría | `PKG_OPERACIONES.registrar_venta` / `registrar_despacho` (ya existente) |
| Inicio de sesión (hash con sal, bloqueo a los 5 intentos), permisos por rol y alcance, consultas, altas y cambios | `PKG_API` (**pendiente de generar**, ver abajo) |
| Dibujar tablas, gráficos, formularios, exportar CSV | Python / Streamlit |

La aplicación se conecta con el usuario **`USR_APP`** (rol `ROL_APP`, solo `EXECUTE` sobre `PKG_API`), nunca con `COMB` ni `SYSTEM`.

## Dos modos

1. **Modo Demo** (por defecto): usa `core/demo_engine.py`, un motor en memoria que replica el contrato de `PKG_API` sobre el esquema real y reproduce las reglas de `PKG_OPERACIONES`. Se verificó con `tests/test_engine.py` (111 comprobaciones de los escenarios V-01…V-10, bidón y despachos de `05_Pruebas_Procedimientos.sql`). **No es la lógica oficial**: sirve para probar la interfaz sin base de datos.
2. **Modo Oracle**: llama a `PKG_API` mediante `oracledb` (modo Thin). Requiere el túnel SSH y `.streamlit/secrets.toml` (copie `secrets.toml.example`).

> **Estado:** el Modo Demo está probado. El Modo Oracle **no se ha probado** porque `PKG_API` aún no existe en la base de datos.

## Roles (6)

| Rol | Puede |
| :-- | :-- |
| `ADMIN_SISTEMA` | Usuarios, personas, vehículos, RUAT, reglas, precios, estaciones, plantas, cisternas. No registra ventas/despachos ni ve auditoría. |
| `SUPERVISOR_ANH` | Dashboard nacional, alertas (puede cambiar su estado), ventas, consumos por persona, auditoría, reportes. |
| `ADMIN_ESTACION` | Surtidores, dispensadores, mediciones de tanques, ventas y alertas de su estación (CI enmascarado), consulta de cupo. |
| `CAJERO` | Registra ventas y ve solo las suyas. |
| `RESP_DESPACHO` | Registra despachos, ve solo los suyos y las existencias de su planta. |
| `AUDITOR` | Solo la bitácora de auditoría. |

## Cambios de esquema que se asumen (aún no aplicados en Oracle)

- `VENTA.ID_USUARIO` y `DESPACHO.ID_USUARIO` (FK a `USUARIO_SISTEMA`): quién registró la operación.
- `USUARIO_SISTEMA.ID_PLANTA` (FK a `PLANTA_ALMACENAMIENTO`).
- `USUARIO_SISTEMA.ROL` con los 6 códigos de arriba.
- `registrar_venta` y `registrar_despacho` reciben el usuario que opera.

## Contrato de `PKG_API` que la interfaz espera

Todos los procedimientos reciben `p_id_usuario` y validan rol y alcance (estación/planta) en la base de datos. Las consultas devuelven `SYS_REFCURSOR`.

| Procedimiento | Parámetros (en orden) |
| :-- | :-- |
| `iniciar_sesion` | usuario, clave, IP, OUT estado, OUT mensaje, OUT cursor (ID_USUARIO, NOMBRE_USUARIO, CI, ROL, ID_ESTACION, ID_PLANTA) |
| `listar` | id_usuario, conjunto, filtros JSON, OUT cursor |
| `guardar` | id_usuario, entidad, acción (`CREAR`/`ACTUALIZAR`/`EDITAR`/`CAMBIAR_ESTADO`/`CAMBIAR_ESTADO_LOTE`/`CAMBIAR_SUBVENCION`/`CERRAR_VIGENCIA`/`ELIMINAR`), clave, datos JSON, OUT estado, OUT mensaje. `EDITAR`: `SURTIDOR` (`CAPACIDAD_MAXIMA`) y `DISPENSADOR` (`ID_COMBUSTIBLE`, `NUMERO_MANGUERA`). `ELIMINAR` solo para `SURTIDOR` y `DISPENSADOR`, y se rechaza (ORA-20140) si hay historial: la pantalla sugiere «Inactivar». `CAMBIAR_ESTADO` y `CAMBIAR_ESTADO_LOTE` (clave = ids separados por coma, todo o nada) de `ALERTA` solo para `SUPERVISOR_ANH`. `CAMBIAR_SUBVENCION` de `REGLA_BIDON` (`ESTADO_SUBVENCION` ACTIVA/INACTIVA) solo para `ADMIN_SISTEMA`. |
| `cotizar_venta` | id_usuario, id_dispensador, ci, placa, cantidad, huella (0/1), OUT estado, mensaje, cupo disponible, cupo asignado, cantidad aceptada, OUT cursor de tramos (`savepoint` + `registrar_venta` + `rollback`) |
| `registrar_venta` | id_usuario, id_dispensador, ci, placa, cantidad, huella, fecha (NULL = ahora), OUT estado, mensaje, id_venta_1, id_venta_2, alertas. Si la cantidad supera el tanque (RUAT): estado `RECHAZADA`, no se guarda la venta y se genera `CARGA_EXCEDE_TANQUE` (igual en `cotizar_venta`). |
| `registrar_despacho` | id_usuario, id_planta, placa_cisterna, id_surtidor, id_combustible, cantidad, fecha (NULL = ahora), OUT estado, mensaje, id_despacho |
| `consultar_cupo` | id_usuario, término (CI/nombre/placa), grupo, OUT cursores: persona, vehículos, cupo, bidón, historial |

Las validaciones de `ELIMINAR`/`ACTUALIZAR` de surtidores y dispensadores, la restricción de alertas al supervisor y la consulta de `VENTAS` (en bidón, `TIPO_VEHICULO` y `TIPO_SERVICIO` van en `NULL`, nunca con el texto «BIDÓN») están en `15_PKG_API_Surtidores_Dispensadores.sql` (**no ejecutado aún**).

Las llamadas usan el nombre con esquema (`COMB.PKG_API`, función `_api()` de `core/db.py`). Lo que falta definir en Oracle está en `DB_CAMBIOS_PENDIENTES.md`.

Los nombres de conjuntos, entidades y columnas devueltas están en `core/config.py` (permisos), `core/demo_engine.py` (`listar`/`guardar`) y `core/db.py` (llamadas).

## Limitaciones conocidas

- La aplicación confía en el `ID_USUARIO` de la sesión de Streamlit: quien controle esa sesión podría llamar a `PKG_API` con otro id. Para producción habría que firmar la sesión o abrir una conexión Oracle por usuario.
- El Modo Demo comparte datos entre todos los visitantes del servidor y se reinicia al reiniciar la aplicación (botón «Restablecer datos de demostración» en el login).
- Contraseña de todos los usuarios demo: `Demo2026!` (solo demo; no es una credencial real).

## Ejecución

```bash
pip install -r requirements.txt
streamlit run streamlit_app.py
```

Pruebas:

```bash
python tests/test_engine.py      # motor demo vs. escenarios de 05_Pruebas_Procedimientos.sql
python tests/test_app.py         # 6 roles, todas las pantallas y flujos de venta/despacho
```

## Seguridad del repositorio

`.streamlit/secrets.toml`, llaves `.pem`, respaldos `.dmp` y cualquier IP, usuario o clave reales **no deben subirse a GitHub** (ya están en `.gitignore`).

### Túnel para el modo Oracle

La aplicación (Python) **no puede usar el túnel integrado de SQL Developer**. Hay que abrir un túnel desde una terminal y dejarla abierta:

`ssh -i RUTA_DE_LA_LLAVE.pem -L 11521:localhost:1521 ubuntu@IP_DE_AWS`

Si SQL Developer también está conectado por su túnel integrado, no hay conflicto mientras éste use otro puerto local (no 11521).
Luego se completa `.streamlit/secrets.toml` con `host = "localhost"`, `port = 11521`, usuario `USR_APP` y su contraseña.
Para iniciar sesión en la aplicación hace falta un usuario del sistema con contraseña real: ver `14_Asignar_Clave_Usuario_App.sql`.
