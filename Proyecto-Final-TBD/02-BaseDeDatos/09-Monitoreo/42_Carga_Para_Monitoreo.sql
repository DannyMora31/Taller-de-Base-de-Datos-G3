-- =====================================================================
-- 42_Carga_Para_Monitoreo.sql   (ejecutar como COMB, Ctrl+A y F5)
-- Enunciado 3.11: genera carga de lectura sobre VENTA durante ~40 segundos
-- para que el monitoreo (vmstat, docker stats, V$) muestre el aumento.
-- SOLO LEE: no modifica datos ni indices. Usa lectura completa (FULL).
-- AVISO: escrito sin poder probarlo en Oracle. Avise a Daniel ANTES de
-- pulsar F5, porque el monitoreo de la VM debe estar corriendo a la vez.
-- =====================================================================
SET SERVEROUTPUT ON
DECLARE
    v_t0     NUMBER := DBMS_UTILITY.GET_TIME;
    v_s      NUMBER;
    v_vueltas PLS_INTEGER := 0;
BEGIN
    DBMS_OUTPUT.PUT_LINE('Inicio de la carga: ' || TO_CHAR(SYSTIMESTAMP, 'HH24:MI:SS'));
    WHILE (DBMS_UTILITY.GET_TIME - v_t0) < 4000 LOOP   -- 4000 centesimas = 40 s
        SELECT /*+ FULL(v) */ NVL(SUM(v.cantidad), 0) INTO v_s
          FROM venta v
         WHERE v.ci_comprador = '2000100'
           AND v.fecha_hora >= TIMESTAMP '2026-09-01 00:00:00'
           AND v.fecha_hora <  TIMESTAMP '2026-10-01 00:00:00';
        v_vueltas := v_vueltas + 1;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE('Fin de la carga:    ' || TO_CHAR(SYSTIMESTAMP, 'HH24:MI:SS'));
    DBMS_OUTPUT.PUT_LINE('Consultas ejecutadas: ' || v_vueltas);
END;
/
