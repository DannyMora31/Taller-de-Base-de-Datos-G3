-- =====================================================================
-- 39_Prueba_Optimizacion_Tiempos.sql   (ejecutar como COMB, Ctrl+A y F5)
-- Enunciado 3.11 - prueba obligatoria de rendimiento y optimizacion.
-- NO MODIFICA DATOS NI INDICES: solo lee. La situacion "SIN indice" se
-- fuerza con el hint FULL(v) (lectura completa de la tabla); la situacion
-- "CON indice" es la consulta normal, que usa IDX_VENTA_CI_FECHA.
-- Complementa al script 19: alli se midieron costos; aqui se mide el
-- TIEMPO EN EL SERVIDOR repitiendo la consulta 300 veces (los tiempos
-- "Transcurrido" de SQL Developer incluyen la red y no sirven para comparar).
-- AVISO: escrito sin poder probarlo en Oracle. Si da error, envielo tal cual.
-- =====================================================================
SET LINESIZE 200
SET PAGESIZE 100
SET SERVEROUTPUT ON
SET FEEDBACK ON

PROMPT === P1. Filas de VENTA (tamano de la tabla) ===
SELECT COUNT(*) AS filas_venta FROM venta;

PROMPT === P2. Plan de ejecucion SIN indice (lectura completa forzada) ===
EXPLAIN PLAN SET STATEMENT_ID = 'T39_SIN' FOR
SELECT /*+ FULL(v) */ SUM(v.cantidad) FROM venta v
 WHERE v.ci_comprador = '2000100'
   AND v.fecha_hora >= TIMESTAMP '2026-09-01 00:00:00'
   AND v.fecha_hora <  TIMESTAMP '2026-10-01 00:00:00';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'T39_SIN', 'BASIC +COST +ROWS'));

PROMPT === P3. Plan de ejecucion CON indice (consulta normal) ===
EXPLAIN PLAN SET STATEMENT_ID = 'T39_CON' FOR
SELECT SUM(v.cantidad) FROM venta v
 WHERE v.ci_comprador = '2000100'
   AND v.fecha_hora >= TIMESTAMP '2026-09-01 00:00:00'
   AND v.fecha_hora <  TIMESTAMP '2026-10-01 00:00:00';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'T39_CON', 'BASIC +COST +ROWS'));

PROMPT === P4. Tiempo en el servidor: 300 compradores, 2 rondas por situacion ===
PROMPT (el tiempo se mide en segundos con DBMS_UTILITY.GET_TIME)
DECLARE
    TYPE t_ci IS TABLE OF venta.ci_comprador%TYPE;
    v_ci   t_ci;
    v_t0   NUMBER;
    v_s    NUMBER;
    v_tot  NUMBER;
    v_sin1 NUMBER; v_sin2 NUMBER; v_con1 NUMBER; v_con2 NUMBER;
    v_tot_sin NUMBER; v_tot_con NUMBER;
BEGIN
    SELECT ci_comprador BULK COLLECT INTO v_ci
      FROM (SELECT DISTINCT ci_comprador FROM venta
             WHERE fecha_hora >= TIMESTAMP '2026-09-01 00:00:00'
             ORDER BY ci_comprador)
     WHERE ROWNUM <= 300;
    DBMS_OUTPUT.PUT_LINE('Compradores usados: ' || v_ci.COUNT);

    -- SIN indice, ronda 1 (incluye cargar datos a memoria)
    v_t0 := DBMS_UTILITY.GET_TIME; v_tot := 0;
    FOR i IN 1 .. v_ci.COUNT LOOP
        SELECT /*+ FULL(v) */ NVL(SUM(v.cantidad), 0) INTO v_s FROM venta v
         WHERE v.ci_comprador = v_ci(i)
           AND v.fecha_hora >= TIMESTAMP '2026-09-01 00:00:00'
           AND v.fecha_hora <  TIMESTAMP '2026-10-01 00:00:00';
        v_tot := v_tot + v_s;
    END LOOP;
    v_sin1 := (DBMS_UTILITY.GET_TIME - v_t0) / 100;

    -- SIN indice, ronda 2 (datos ya en memoria)
    v_t0 := DBMS_UTILITY.GET_TIME; v_tot := 0;
    FOR i IN 1 .. v_ci.COUNT LOOP
        SELECT /*+ FULL(v) */ NVL(SUM(v.cantidad), 0) INTO v_s FROM venta v
         WHERE v.ci_comprador = v_ci(i)
           AND v.fecha_hora >= TIMESTAMP '2026-09-01 00:00:00'
           AND v.fecha_hora <  TIMESTAMP '2026-10-01 00:00:00';
        v_tot := v_tot + v_s;
    END LOOP;
    v_sin2 := (DBMS_UTILITY.GET_TIME - v_t0) / 100;
    v_tot_sin := v_tot;

    -- CON indice, ronda 1
    v_t0 := DBMS_UTILITY.GET_TIME; v_tot := 0;
    FOR i IN 1 .. v_ci.COUNT LOOP
        SELECT NVL(SUM(v.cantidad), 0) INTO v_s FROM venta v
         WHERE v.ci_comprador = v_ci(i)
           AND v.fecha_hora >= TIMESTAMP '2026-09-01 00:00:00'
           AND v.fecha_hora <  TIMESTAMP '2026-10-01 00:00:00';
        v_tot := v_tot + v_s;
    END LOOP;
    v_con1 := (DBMS_UTILITY.GET_TIME - v_t0) / 100;

    -- CON indice, ronda 2
    v_t0 := DBMS_UTILITY.GET_TIME; v_tot := 0;
    FOR i IN 1 .. v_ci.COUNT LOOP
        SELECT NVL(SUM(v.cantidad), 0) INTO v_s FROM venta v
         WHERE v.ci_comprador = v_ci(i)
           AND v.fecha_hora >= TIMESTAMP '2026-09-01 00:00:00'
           AND v.fecha_hora <  TIMESTAMP '2026-10-01 00:00:00';
        v_tot := v_tot + v_s;
    END LOOP;
    v_con2 := (DBMS_UTILITY.GET_TIME - v_t0) / 100;
    v_tot_con := v_tot;

    DBMS_OUTPUT.PUT_LINE('SIN indice  ronda 1: ' || v_sin1 || ' s   ronda 2: ' || v_sin2 || ' s');
    DBMS_OUTPUT.PUT_LINE('CON indice  ronda 1: ' || v_con1 || ' s   ronda 2: ' || v_con2 || ' s');
    IF v_con2 > 0 THEN
        DBMS_OUTPUT.PUT_LINE('Mejora (ronda 2): ' || ROUND(v_sin2 / v_con2, 1) || ' veces mas rapido');
    ELSE
        DBMS_OUTPUT.PUT_LINE('Con indice: menos de 0.01 s en la ronda 2 (mejora muy grande, no medible).');
    END IF;
    DBMS_OUTPUT.PUT_LINE('Control: suma total SIN indice = ' || v_tot_sin ||
                         ' | CON indice = ' || v_tot_con ||
                         CASE WHEN v_tot_sin = v_tot_con THEN '  -> IGUALES (mismo resultado)'
                              ELSE '  -> DISTINTAS (revisar)' END);
END;
/

PROMPT === P5. Comparacion de costos del optimizador ===
SELECT statement_id, cost, cardinality
  FROM plan_table
 WHERE id = 0 AND statement_id IN ('T39_SIN', 'T39_CON')
 ORDER BY statement_id DESC;

DELETE FROM plan_table WHERE statement_id IN ('T39_SIN', 'T39_CON');
COMMIT;
