-- ============================================================================
-- 19_Indices_Rendimiento.sql   (ejecutar como COMB, con la base ya poblada)
-- Enunciado 3.11: prueba de rendimiento. Se mide una consulta SIN indice
-- (indices en INVISIBLE), se hace visible el indice y se vuelve a medir.
-- Ejecute BLOQUE POR BLOQUE (seleccione el bloque y F5) y guarde la salida.
-- ============================================================================
SET LINESIZE 200
SET PAGESIZE 200
SET TIMING ON
SET SERVEROUTPUT ON

-- ---- BLOQUE 0: estadisticas del optimizador -----------------------------------
BEGIN
    DBMS_STATS.GATHER_SCHEMA_STATS(ownname => 'COMB', cascade => TRUE);
END;
/

-- ---- BLOQUE 1: indices nuevos (nacen INVISIBLES) y los de soporte tambien ---------
DECLARE
    PROCEDURE crear(p_sql VARCHAR2) IS BEGIN EXECUTE IMMEDIATE p_sql;
    EXCEPTION WHEN OTHERS THEN IF SQLCODE NOT IN (-955, -1408) THEN RAISE; END IF; END;
BEGIN
    crear('CREATE INDEX IDX_VENTA_FECHA ON VENTA (FECHA_HORA) INVISIBLE');
    crear('CREATE INDEX IDX_VENTA_PLACA ON VENTA (PLACA_VEHICULO, FECHA_HORA) INVISIBLE');
    crear('CREATE INDEX IDX_ALERTA_TIPO_FECHA ON ALERTA (TIPO_ALERTA, FECHA_HORA) INVISIBLE');
    crear('CREATE INDEX IDX_ALERTA_CI ON ALERTA (CI) INVISIBLE');
    crear('CREATE INDEX IDX_VEHICULO_CI ON VEHICULO (CI) INVISIBLE');
    crear('CREATE INDEX IDX_RUAT_PROPIETARIO ON RUAT (CI_PROPIETARIO) INVISIBLE');
END;
/
ALTER INDEX IDX_VENTA_CI_FECHA       INVISIBLE;
ALTER INDEX IDX_VENTA_DISP_FECHA     INVISIBLE;
ALTER INDEX IDX_DESP_SURT_COMB_FECHA INVISIBLE;

SELECT index_name, table_name, visibility FROM user_indexes
 WHERE index_name LIKE 'IDX\_%' ESCAPE '\' ORDER BY table_name, index_name;

-- ---- BLOQUE 2: PRUEBA A - consumo de una persona en un periodo (SIN indice) --------
-- Es la consulta que usa el sistema para validar cupos: ventas de un CI por rango de fechas.
EXPLAIN PLAN SET STATEMENT_ID = 'A_SIN' FOR
SELECT SUM(cantidad), COUNT(*) FROM venta
 WHERE ci_comprador = '2000100' AND fecha_hora >= TIMESTAMP '2026-09-01 00:00:00' AND fecha_hora < TIMESTAMP '2026-10-01 00:00:00';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'A_SIN', 'BASIC +COST +ROWS +BYTES'));
SELECT SUM(cantidad), COUNT(*) FROM venta
 WHERE ci_comprador = '2000100' AND fecha_hora >= TIMESTAMP '2026-09-01 00:00:00' AND fecha_hora < TIMESTAMP '2026-10-01 00:00:00';

-- ---- BLOQUE 3: PRUEBA B - alertas de un tipo en un mes (SIN indice) ----------------
EXPLAIN PLAN SET STATEMENT_ID = 'B_SIN' FOR
SELECT COUNT(*) FROM alerta
 WHERE tipo_alerta = 'COMPRADOR_NO_PROPIETARIO' AND fecha_hora >= TIMESTAMP '2026-09-01 00:00:00' AND fecha_hora < TIMESTAMP '2026-10-01 00:00:00';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'B_SIN', 'BASIC +COST +ROWS +BYTES'));
SELECT COUNT(*) FROM alerta
 WHERE tipo_alerta = 'COMPRADOR_NO_PROPIETARIO' AND fecha_hora >= TIMESTAMP '2026-09-01 00:00:00' AND fecha_hora < TIMESTAMP '2026-10-01 00:00:00';

-- ---- BLOQUE 4: PRUEBA C - ventas de un dispensador en un dia (SIN indice) -----------
EXPLAIN PLAN SET STATEMENT_ID = 'C_SIN' FOR
SELECT SUM(cantidad) FROM venta
 WHERE id_dispensador = 10 AND fecha_hora >= TIMESTAMP '2026-10-15 00:00:00' AND fecha_hora < TIMESTAMP '2026-10-16 00:00:00';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'C_SIN', 'BASIC +COST +ROWS +BYTES'));
SELECT SUM(cantidad) FROM venta
 WHERE id_dispensador = 10 AND fecha_hora >= TIMESTAMP '2026-10-15 00:00:00' AND fecha_hora < TIMESTAMP '2026-10-16 00:00:00';

-- ---- BLOQUE 5: OPTIMIZACION - hacer visibles los indices -----------------------------
ALTER INDEX IDX_VENTA_CI_FECHA       VISIBLE;
ALTER INDEX IDX_VENTA_DISP_FECHA     VISIBLE;
ALTER INDEX IDX_DESP_SURT_COMB_FECHA VISIBLE;
ALTER INDEX IDX_VENTA_FECHA          VISIBLE;
ALTER INDEX IDX_VENTA_PLACA          VISIBLE;
ALTER INDEX IDX_ALERTA_TIPO_FECHA    VISIBLE;
ALTER INDEX IDX_ALERTA_CI            VISIBLE;
ALTER INDEX IDX_VEHICULO_CI          VISIBLE;
ALTER INDEX IDX_RUAT_PROPIETARIO     VISIBLE;

-- ---- BLOQUE 6: las MISMAS tres pruebas, CON indice -----------------------------------
EXPLAIN PLAN SET STATEMENT_ID = 'A_CON' FOR
SELECT SUM(cantidad), COUNT(*) FROM venta
 WHERE ci_comprador = '2000100' AND fecha_hora >= TIMESTAMP '2026-09-01 00:00:00' AND fecha_hora < TIMESTAMP '2026-10-01 00:00:00';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'A_CON', 'BASIC +COST +ROWS +BYTES'));
SELECT SUM(cantidad), COUNT(*) FROM venta
 WHERE ci_comprador = '2000100' AND fecha_hora >= TIMESTAMP '2026-09-01 00:00:00' AND fecha_hora < TIMESTAMP '2026-10-01 00:00:00';

EXPLAIN PLAN SET STATEMENT_ID = 'B_CON' FOR
SELECT COUNT(*) FROM alerta
 WHERE tipo_alerta = 'COMPRADOR_NO_PROPIETARIO' AND fecha_hora >= TIMESTAMP '2026-09-01 00:00:00' AND fecha_hora < TIMESTAMP '2026-10-01 00:00:00';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'B_CON', 'BASIC +COST +ROWS +BYTES'));
SELECT COUNT(*) FROM alerta
 WHERE tipo_alerta = 'COMPRADOR_NO_PROPIETARIO' AND fecha_hora >= TIMESTAMP '2026-09-01 00:00:00' AND fecha_hora < TIMESTAMP '2026-10-01 00:00:00';

EXPLAIN PLAN SET STATEMENT_ID = 'C_CON' FOR
SELECT SUM(cantidad) FROM venta
 WHERE id_dispensador = 10 AND fecha_hora >= TIMESTAMP '2026-10-15 00:00:00' AND fecha_hora < TIMESTAMP '2026-10-16 00:00:00';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'C_CON', 'BASIC +COST +ROWS +BYTES'));
SELECT SUM(cantidad) FROM venta
 WHERE id_dispensador = 10 AND fecha_hora >= TIMESTAMP '2026-10-15 00:00:00' AND fecha_hora < TIMESTAMP '2026-10-16 00:00:00';

-- ---- BLOQUE 7: comparacion de costos (A, B, C: SIN vs CON) -----------------------------
SELECT SUBSTR(statement_id, 1, 1) prueba, SUBSTR(statement_id, 3) situacion, cost, cardinality
  FROM plan_table WHERE id = 0 AND statement_id IN ('A_SIN','A_CON','B_SIN','B_CON','C_SIN','C_CON')
 ORDER BY 1, 2 DESC;
