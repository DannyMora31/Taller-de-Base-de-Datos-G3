-- ============================================================================
-- 32_Limpiar_Despacho_Prueba.sql   (ejecutar como COMB)
-- Borra el despacho de prueba 1422 (20/12/2026, usuario 5, surtidor 267, 500 L)
-- y su fila en AUDITORIA_DESPACHO y AUDITORIA_GENERAL.
-- NO se ha ejecutado (no hay Oracle donde se genero). Primero ENSAYO (NO).
-- ============================================================================
SET SERVEROUTPUT ON
SET VERIFY OFF
DEFINE aplicar = NO

DECLARE
    v_aplicar VARCHAR2(2) := UPPER('&aplicar');
    v_n NUMBER; v_ad NUMBER := 0; v_ag NUMBER := 0; v_d NUMBER := 0;
    v_antes NUMBER; v_despues NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_antes FROM despacho;
    SELECT COUNT(*) INTO v_n FROM despacho
     WHERE id_despacho = 1422 AND id_usuario = 5 AND id_surtidor = 267
       AND fecha_hora >= TIMESTAMP '2026-12-20 00:00:00';
    IF v_n = 0 THEN
        RAISE_APPLICATION_ERROR(-20900, 'El despacho 1422 no existe o no es el de prueba. No se borra nada.');
    END IF;
    FOR r IN (SELECT id_auditoria FROM auditoria_despacho WHERE id_despacho = 1422) LOOP
        DELETE FROM auditoria_despacho WHERE id_auditoria = r.id_auditoria;
        v_ad := v_ad + SQL%ROWCOUNT;
        DELETE FROM auditoria_general WHERE id_auditoria = r.id_auditoria;
        v_ag := v_ag + SQL%ROWCOUNT;
    END LOOP;
    DELETE FROM despacho WHERE id_despacho = 1422;
    v_d := SQL%ROWCOUNT;
    SELECT COUNT(*) INTO v_despues FROM despacho;
    DBMS_OUTPUT.PUT_LINE('Despachos borrados ......... ' || v_d);
    DBMS_OUTPUT.PUT_LINE('auditoria_despacho borradas  ' || v_ad);
    DBMS_OUTPUT.PUT_LINE('auditoria_general borradas . ' || v_ag);
    DBMS_OUTPUT.PUT_LINE('Despachos antes/despues .... ' || v_antes || ' / ' || v_despues);
    IF v_aplicar = 'SI' THEN
        COMMIT;  DBMS_OUTPUT.PUT_LINE('>>> APLICADO (COMMIT).');
    ELSE
        ROLLBACK; DBMS_OUTPUT.PUT_LINE('>>> ENSAYO: se hizo ROLLBACK, no se cambio nada.');
    END IF;
EXCEPTION WHEN OTHERS THEN
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('ERROR: ' || SQLERRM || ' -> se hizo ROLLBACK.');
END;
/
