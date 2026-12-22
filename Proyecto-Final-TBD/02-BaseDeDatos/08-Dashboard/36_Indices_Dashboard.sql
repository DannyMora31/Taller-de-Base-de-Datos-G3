-- ============================================================================
-- 36_Indices_Dashboard.sql   (SOLO LECTURA - ejecutar como COMB, Ctrl+A y F5)
-- Mide cuanto tarda cada indicador del dashboard y muestra el plan de ejecucion
-- de las consultas mas pesadas, para ver si usan indices. NO crea ni cambia nada
-- (EXPLAIN PLAN solo escribe en PLAN_TABLE, que es temporal). Puede tardar 1 a 2 minutos.
-- Pegue la salida COMPLETA. No se pudo ejecutar al generarlo.
-- ============================================================================
SET LINESIZE 200
SET PAGESIZE 200
SET TIMING ON
SET FEEDBACK ON

PROMPT === 0. Indices de VENTA, ALERTA, DESPACHO, VEHICULO y RUAT (todos deben estar VISIBLE) ===
SELECT table_name, index_name, visibility FROM user_indexes
 WHERE table_name IN ('VENTA', 'ALERTA', 'DESPACHO', 'VEHICULO', 'RUAT', 'EXISTENCIA_SURTIDOR')
   AND index_name NOT LIKE 'SYS\_%' ESCAPE '\'
 ORDER BY table_name, index_name;

PROMPT === 1. Tiempo de cada indicador (consulta con los filtros por defecto de la pantalla) ===
PROMPT --- 1. Consumo vs cupo
SELECT COUNT(*) FROM v_dash_consumo_exceso WHERE pct_del_cupo >= 150;
PROMPT --- 2. Mas del doble del tanque en 24 h
SELECT COUNT(*) FROM v_dash_acum_24h
 WHERE fecha_hora >= DATE '2026-11-15' AND fecha_hora < DATE '2026-12-15';
PROMPT --- 3. Concentracion de compras
SELECT COUNT(*) FROM v_dash_concentracion WHERE vehiculos_usados >= 2 AND mes >= DATE '2026-11-01';
PROMPT --- 4. Balance por estacion
SELECT COUNT(*) FROM v_dash_balance;
PROMPT --- 5. Autonomia
SELECT COUNT(*) FROM v_dash_autonomia;
PROMPT --- 6. Ventas por periodo
SELECT COUNT(*) FROM v_dash_ventas_periodo;
PROMPT --- 7. Alertas
SELECT COUNT(*) FROM v_dash_alertas
 WHERE fecha_hora >= DATE '2026-11-15' AND fecha_hora < DATE '2026-12-15';
PROMPT --- 8. Temporal
SELECT COUNT(*) FROM v_dash_temporal WHERE dia >= DATE '2026-11-15' AND dia < DATE '2026-12-15';
PROMPT --- 9. Abastecimiento cruzado
SELECT COUNT(*) FROM v_dash_cruzado
 WHERE fecha_actual >= DATE '2026-11-15' AND fecha_actual < DATE '2026-12-15';

PROMPT === 2. Plan de ejecucion: indicador 2 (ventana de 24 h) ===
EXPLAIN PLAN SET STATEMENT_ID = 'DASH_2' FOR
SELECT COUNT(*) FROM v_dash_acum_24h WHERE fecha_hora >= DATE '2026-11-15' AND fecha_hora < DATE '2026-12-15';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'DASH_2', 'BASIC +COST +ROWS'));

PROMPT === 3. Plan de ejecucion: indicador 5 (autonomia) ===
EXPLAIN PLAN SET STATEMENT_ID = 'DASH_5' FOR
SELECT COUNT(*) FROM v_dash_autonomia;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'DASH_5', 'BASIC +COST +ROWS'));

PROMPT === 4. Plan de ejecucion: indicador 7 (alertas del periodo) ===
EXPLAIN PLAN SET STATEMENT_ID = 'DASH_7' FOR
SELECT COUNT(*) FROM v_dash_alertas WHERE fecha_hora >= DATE '2026-11-15' AND fecha_hora < DATE '2026-12-15';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'DASH_7', 'BASIC +COST +ROWS'));

PROMPT === 5. Plan de ejecucion: indicador 9 (abastecimiento cruzado) ===
EXPLAIN PLAN SET STATEMENT_ID = 'DASH_9' FOR
SELECT COUNT(*) FROM v_dash_cruzado WHERE fecha_actual >= DATE '2026-11-15' AND fecha_actual < DATE '2026-12-15';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'DASH_9', 'BASIC +COST +ROWS'));

PROMPT === FIN ===
