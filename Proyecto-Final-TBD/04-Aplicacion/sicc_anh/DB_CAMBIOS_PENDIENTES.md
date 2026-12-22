# Cambios pendientes en la base de datos (para quien prepara PKG_API / PKG_OPERACIONES)

La interfaz y el Modo Demo ya siguen el contrato acordado (`EDITAR`, `ELIMINAR`, `CAMBIAR_ESTADO_LOTE`,
`CAMBIAR_SUBVENCION`, bidón con `TIPO_VEHICULO`/`TIPO_SERVICIO` en NULL y rechazo `CARGA_EXCEDE_TANQUE`).
Estos puntos **no están en el contrato** y conviene definirlos en Oracle. No se ejecutó nada contra la base de datos.

| # | Qué falta o hay que confirmar | Para qué pantalla | Qué hace hoy la interfaz |
|---|---|---|---|
| 1 | **Texto del mensaje de `CARGA_EXCEDE_TANQUE`** en `registrar_venta` y `cotizar_venta`. Propuesta: `p_mensaje = 'CARGA_EXCEDE_TANQUE: La cantidad (90 L) supera la capacidad del tanque (80 L). La venta no se puede realizar.'` (con `m³` para GAS). Ningún parámetro OUT devuelve la capacidad del tanque. | Registrar venta (cajero) | Quita el prefijo `CARGA_EXCEDE_TANQUE:` y muestra el resto del mensaje en el aviso rojo. Si el mensaje no trae la frase, arma una sin la capacidad: «La cantidad (90 L) supera la capacidad del tanque. La venta no se puede realizar.» |
| 2 | **`cotizar_venta` debe incluir los códigos de alerta** que se generarían (hoy su firma no tiene `p_alertas`). Basta con que el mensaje contenga `CARGA_EXCEDE_TANQUE` cuando el estado sea `RECHAZADA`. | Registrar venta, botón «Calcular» | Detecta el rechazo por `estado = 'RECHAZADA'` y por el texto `CARGA_EXCEDE_TANQUE` en el mensaje. |
| 3 | **Ancla de la alerta `CARGA_EXCEDE_TANQUE` cuando la venta se rechaza.** Como no se guarda la venta, `ALERTA.ID_VENTA` queda NULL. En el Modo Demo la alerta se ancla a `PLACA_VEHICULO` (y su `CI` queda NULL). Confirmar que el CHECK de anclas de `ALERTA` lo permite, y que la alerta se confirma (COMMIT) aunque la venta no se guarde. | Alertas de fiscalización | `core/db.py` hace `COMMIT` después de `registrar_venta` también cuando está rechazada, para que la alerta quede guardada. |
| 4 | **`listar('RUAT')` sin columna `GRUPO`.** El filtro por grupo de combustible (LIQUIDO/GAS) la necesita. | Personas, vehículos y RUAT | La pantalla la obtiene cruzando con `listar('COMBUSTIBLES')` por nombre. Si Oracle agrega `GRUPO` a `RUAT`, se usa directamente. |
| 5 | **Esquema del paquete.** La interfaz llama a `COMB.PKG_API.xxx` (función `_api()` en `core/db.py`). Si el dueño del paquete no es `COMB`, se puede indicar `schema = "OTRO"` en la sección `[oracle]` de `secrets.toml`. `USR_APP` necesita `EXECUTE` sobre `COMB.PKG_API`. | Todas | — |
| 6 | **`ACTUALIZAR` en `SURTIDOR` y `DISPENSADOR`.** La interfaz ya no lo usa (usa `EDITAR`). Puede quedar en el paquete o retirarse; `15_PKG_API_Surtidores_Dispensadores.sql` todavía lo valida. | Surtidores y dispensadores | — |
