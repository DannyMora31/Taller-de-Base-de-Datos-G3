-- ============================================================================
-- 37_Limpiar_Estacion_Prueba.sql   (ejecutar como COMB)
-- Borra la estacion de prueba "ESTACION PRUEBA" (ID 23, sin coordenadas), creada desde la
-- interfaz, junto con sus surtidores, dispensadores y existencias de prueba.
-- SEGURIDAD: no borra nada si la estacion tiene ventas, despachos o usuarios asignados.
-- NO se ha ejecutado (no hay Oracle donde se genero). Primero ENSAYO (NO), luego SI.
-- ============================================================================
SET SERVEROUTPUT ON
SET VERIFY OFF
DEFINE aplicar = NO

DECLARE
    v_est      CONSTANT NUMBER := 23;
    v_aplicar  VARCHAR2(2) := UPPER('&aplicar');
    v_nombre   estacion_servicio.nombre%TYPE;
    v_surt NUMBER; v_disp NUMBER; v_exis NUMBER; v_vent NUMBER; v_desp NUMBER; v_usu NUMBER;
    v_n NUMBER; v_antes NUMBER; v_despues NUMBER;
BEGIN
    BEGIN
        SELECT nombre INTO v_nombre FROM estacion_servicio WHERE id_estacion = v_est;
    EXCEPTION WHEN NO_DATA_FOUND THEN
        DBMS_OUTPUT.PUT_LINE('La estacion ' || v_est || ' ya no existe. No hay nada que borrar.');
        RETURN;
    END;
    IF v_nombre <> 'ESTACION PRUEBA' THEN
        RAISE_APPLICATION_ERROR(-20900, 'La estacion ' || v_est || ' se llama "' || v_nombre || '", no es la de prueba. No se borra nada.');
    END IF;
    SELECT COUNT(*) INTO v_antes FROM estacion_servicio;

    SELECT COUNT(*) INTO v_surt FROM surtidor WHERE id_estacion = v_est;
    SELECT COUNT(*) INTO v_disp FROM dispensador WHERE id_surtidor IN (SELECT id_surtidor FROM surtidor WHERE id_estacion = v_est);
    SELECT COUNT(*) INTO v_exis FROM existencia_surtidor WHERE id_surtidor IN (SELECT id_surtidor FROM surtidor WHERE id_estacion = v_est);
    SELECT COUNT(*) INTO v_vent FROM venta WHERE id_dispensador IN
        (SELECT id_dispensador FROM dispensador WHERE id_surtidor IN (SELECT id_surtidor FROM surtidor WHERE id_estacion = v_est));
    SELECT COUNT(*) INTO v_desp FROM despacho WHERE id_surtidor IN (SELECT id_surtidor FROM surtidor WHERE id_estacion = v_est);
    SELECT COUNT(*) INTO v_usu FROM usuario_sistema WHERE id_estacion = v_est;

    DBMS_OUTPUT.PUT_LINE('Estacion ' || v_est || ': ' || v_nombre);
    DBMS_OUTPUT.PUT_LINE('  surtidores ........ ' || v_surt);
    DBMS_OUTPUT.PUT_LINE('  dispensadores ..... ' || v_disp);
    DBMS_OUTPUT.PUT_LINE('  existencias ....... ' || v_exis);
    DBMS_OUTPUT.PUT_LINE('  ventas ............ ' || v_vent);
    DBMS_OUTPUT.PUT_LINE('  despachos ......... ' || v_desp);
    DBMS_OUTPUT.PUT_LINE('  usuarios asignados  ' || v_usu);

    IF v_vent > 0 OR v_desp > 0 OR v_usu > 0 THEN
        RAISE_APPLICATION_ERROR(-20901, 'La estacion tiene ventas, despachos o usuarios asignados. No se borra nada: revisar a mano.');
    END IF;

    DELETE FROM existencia_surtidor WHERE id_surtidor IN (SELECT id_surtidor FROM surtidor WHERE id_estacion = v_est);
    DELETE FROM dispensador         WHERE id_surtidor IN (SELECT id_surtidor FROM surtidor WHERE id_estacion = v_est);
    DELETE FROM surtidor            WHERE id_estacion = v_est;
    DELETE FROM estacion_servicio   WHERE id_estacion = v_est;
    v_n := SQL%ROWCOUNT;

    SELECT COUNT(*) INTO v_despues FROM estacion_servicio;
    DBMS_OUTPUT.PUT_LINE('Estaciones borradas ..... ' || v_n);
    DBMS_OUTPUT.PUT_LINE('Estaciones antes/despues  ' || v_antes || ' / ' || v_despues);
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
