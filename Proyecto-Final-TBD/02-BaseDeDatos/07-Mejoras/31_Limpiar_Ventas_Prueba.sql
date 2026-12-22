-- ============================================================================
-- 31_Limpiar_Ventas_Prueba.sql   (ejecutar como COMB)
-- Borra las 6 ventas hechas en pruebas de la interfaz (19 y 20/12/2026):
--   66759, 66762, 66785, 66788, 66791, 66795
-- junto con sus filas dependientes: ALERTA (por id_venta), AUDITORIA_VENTA y
-- las filas de AUDITORIA_GENERAL que esa auditoria referencia.
-- NO se ha ejecutado (no hay Oracle donde se genero). Primero ENSAYO (NO).
-- Uso:  1) dejar aplicar = NO, F5, revisar.  2) cambiar a SI, F5.
-- ============================================================================
SET SERVEROUTPUT ON
SET VERIFY OFF
DEFINE aplicar = NO

DECLARE
    TYPE t_ids IS TABLE OF NUMBER;
    v_ids   t_ids := t_ids(66759, 66762, 66785, 66788, 66791, 66795);
    v_aplicar VARCHAR2(2) := UPPER('&aplicar');
    v_n NUMBER; v_ale NUMBER := 0; v_av NUMBER := 0; v_ag NUMBER := 0; v_v NUMBER := 0;
    v_ventas_antes NUMBER; v_ventas_despues NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_ventas_antes FROM venta;
    -- Seguridad: solo se borran ventas de las fechas de prueba y del usuario 2 (cajero1)
    FOR i IN 1 .. v_ids.COUNT LOOP
        SELECT COUNT(*) INTO v_n FROM venta
         WHERE id_venta = v_ids(i) AND id_usuario = 2
           AND fecha_hora >= TIMESTAMP '2026-12-19 00:00:00';
        IF v_n = 0 THEN
            RAISE_APPLICATION_ERROR(-20900, 'La venta ' || v_ids(i) ||
              ' no existe o no es de prueba (usuario 2, desde 19/12). No se borra nada.');
        END IF;
    END LOOP;

    FOR i IN 1 .. v_ids.COUNT LOOP
        DELETE FROM alerta WHERE id_venta = v_ids(i);
        v_ale := v_ale + SQL%ROWCOUNT;

        -- primero la fila hija, luego la general
        FOR r IN (SELECT id_auditoria FROM auditoria_venta WHERE id_venta = v_ids(i)) LOOP
            DELETE FROM auditoria_venta WHERE id_auditoria = r.id_auditoria;
            v_av := v_av + SQL%ROWCOUNT;
            DELETE FROM auditoria_general WHERE id_auditoria = r.id_auditoria;
            v_ag := v_ag + SQL%ROWCOUNT;
        END LOOP;

        DELETE FROM venta WHERE id_venta = v_ids(i);
        v_v := v_v + SQL%ROWCOUNT;
    END LOOP;

    SELECT COUNT(*) INTO v_ventas_despues FROM venta;
    DBMS_OUTPUT.PUT_LINE('Ventas borradas ......... ' || v_v);
    DBMS_OUTPUT.PUT_LINE('Alertas borradas ........ ' || v_ale);
    DBMS_OUTPUT.PUT_LINE('auditoria_venta borradas  ' || v_av);
    DBMS_OUTPUT.PUT_LINE('auditoria_general borr. . ' || v_ag);
    DBMS_OUTPUT.PUT_LINE('Ventas antes/despues .... ' || v_ventas_antes || ' / ' || v_ventas_despues);

    IF v_aplicar = 'SI' THEN
        COMMIT;
        DBMS_OUTPUT.PUT_LINE('>>> APLICADO (COMMIT).');
    ELSE
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('>>> ENSAYO: se hizo ROLLBACK, no se cambio nada.');
    END IF;
EXCEPTION WHEN OTHERS THEN
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('ERROR: ' || SQLERRM || ' -> se hizo ROLLBACK.');
END;
/
