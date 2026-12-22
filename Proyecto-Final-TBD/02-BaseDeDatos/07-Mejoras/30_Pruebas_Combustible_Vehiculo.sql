-- ============================================================================
-- 30_Pruebas_Combustible_Vehiculo.sql
-- Prueba la regla del script 29: el dispensador debe entregar la misma familia de combustible
-- que la del vehiculo en RUAT. Se ejecuta como COMB con F5 (todo el bloque). Termina con ROLLBACK.
-- Requiere 29 ya ejecutado. IDs de combustible: 1,2,3 = gasolinas | 4 = diesel | 5 = GNV.
-- ESTADO: NO se pudo ejecutar al generarlo (no hay Oracle en el entorno de trabajo).
-- ============================================================================
SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF

DECLARE
    v_ok NUMBER := 0;  v_fail NUMBER := 0;
    v_est VARCHAR2(30);  v_msg VARCHAR2(600);
    v_id NUMBER;  v_id2 NUMBER;  v_al VARCHAR2(200);
    v_n NUMBER;  v_m NUMBER;  v_ant NUMBER;
    c SYS_REFCURSOR;
    d_gas NUMBER;  d_gas2 NUMBER;  d_die NUMBER;  d_gnv NUMBER;

    PROCEDURE res (p_id VARCHAR2, p_desc VARCHAR2, p_cond BOOLEAN, p_info VARCHAR2 DEFAULT NULL) IS
    BEGIN
        IF p_cond THEN v_ok := v_ok + 1; DBMS_OUTPUT.PUT_LINE('OK    ' || p_id || ' ' || p_desc);
        ELSE v_fail := v_fail + 1; DBMS_OUTPUT.PUT_LINE('FALLA ' || p_id || ' ' || p_desc || ' -> ' || p_info); END IF;
    END res;

    FUNCTION disp (p_comb NUMBER) RETURN NUMBER IS
        r NUMBER;
    BEGIN
        SELECT MIN(d.id_dispensador) INTO r
          FROM dispensador d JOIN surtidor s ON s.id_surtidor = d.id_surtidor
         WHERE s.id_estacion = 1 AND d.id_combustible = p_comb AND d.estado = 'ACTIVO' AND s.estado = 'ACTIVO';
        RETURN r;
    END disp;

    PROCEDURE vender (p_disp NUMBER, p_placa VARCHAR2, p_cant NUMBER) IS
    BEGIN
        PKG_API.registrar_venta(2, p_disp, 'T-3101', p_placa, p_cant, 1, NULL, v_est, v_msg, v_id, v_id2, v_al);
    END vender;
BEGIN
    DBMS_OUTPUT.PUT_LINE('=== Pruebas 29: combustible del dispensador vs combustible del vehiculo ===');
    d_gas := disp(1);  d_gas2 := disp(2);  d_die := disp(4);  d_gnv := disp(5);
    res('P-00', 'hay dispensadores activos de gasolina normal, especial, diesel (estacion 1)',
        d_gas IS NOT NULL AND d_gas2 IS NOT NULL AND d_die IS NOT NULL, d_gas || '/' || d_gas2 || '/' || d_die);
    res('P-01', 'hay dispensador de GNV en la estacion 1 (si no, se omiten T-04/T-05)', d_gnv IS NOT NULL, 'sin GNV en estacion 1');

    INSERT INTO persona (ci, nombre, apellido) VALUES ('T-3101', 'COMB', 'PRUEBA');
    -- YT-92 = vehiculo DIESEL, YT-93 = vehiculo GASOLINA NORMAL (mismo dueno, tanque 80)
    INSERT INTO vehiculo (placa_vehiculo, ci, id_tipo_vehiculo) VALUES ('YT-92', 'T-3101', 1);
    INSERT INTO ruat (placa_vehiculo, marca, modelo, capacidad_tanque, id_tipo_servicio, ci_propietario, id_combustible)
    VALUES ('YT-92', 'PRUEBA', 'DIESEL', 80, 1, 'T-3101', 4);
    INSERT INTO vehiculo (placa_vehiculo, ci, id_tipo_vehiculo) VALUES ('YT-93', 'T-3101', 1);
    INSERT INTO ruat (placa_vehiculo, marca, modelo, capacidad_tanque, id_tipo_servicio, ci_propietario, id_combustible)
    VALUES ('YT-93', 'PRUEBA', 'GASOLINA', 80, 1, 'T-3101', 1);

    SELECT COUNT(*) INTO v_m FROM venta;

    -- vehiculo DIESEL
    SELECT COUNT(*) INTO v_ant FROM alerta WHERE tipo_alerta = 'COMBUSTIBLE_NO_COINCIDE' AND placa_vehiculo = 'YT-92';
    vender(d_gas, 'YT-92', 20);
    res('T-01', 'auto DIESEL carga GASOLINA -> RECHAZADA', v_est = 'RECHAZADA', v_est || ' ' || v_msg);
    res('T-02', 'el mensaje nombra COMBUSTIBLE_NO_COINCIDE', v_msg LIKE '%COMBUSTIBLE_NO_COINCIDE%', v_msg);
    SELECT COUNT(*) INTO v_n FROM venta;
    res('T-03', 'no se guardo ninguna venta', v_n = v_m, v_m || '->' || v_n);
    SELECT COUNT(*) INTO v_n FROM alerta WHERE tipo_alerta = 'COMBUSTIBLE_NO_COINCIDE' AND placa_vehiculo = 'YT-92' AND id_venta IS NULL;
    res('T-04', 'quedo alerta COMBUSTIBLE_NO_COINCIDE anclada a la placa', v_n = v_ant + 1, v_ant || '->' || v_n);
    IF d_gnv IS NOT NULL THEN
        vender(d_gnv, 'YT-92', 20);
        res('T-05', 'auto DIESEL carga GNV -> RECHAZADA', v_est = 'RECHAZADA' AND v_msg LIKE '%COMBUSTIBLE_NO_COINCIDE%', v_est || ' ' || v_msg);
    END IF;
    vender(d_die, 'YT-92', 20);
    res('T-06', 'auto DIESEL carga DIESEL -> se vende', v_est <> 'RECHAZADA' AND v_id IS NOT NULL, v_est || ' ' || v_msg);

    -- vehiculo GASOLINA NORMAL
    vender(d_die, 'YT-93', 20);
    res('T-07', 'auto GASOLINA carga DIESEL -> RECHAZADA', v_est = 'RECHAZADA' AND v_msg LIKE '%COMBUSTIBLE_NO_COINCIDE%', v_est || ' ' || v_msg);
    vender(d_gas, 'YT-93', 20);
    res('T-08', 'auto GASOLINA NORMAL carga GASOLINA NORMAL -> se vende', v_est <> 'RECHAZADA' AND v_id IS NOT NULL, v_est || ' ' || v_msg);
    vender(d_gas2, 'YT-93', 10);
    res('T-09', 'auto GASOLINA NORMAL carga GASOLINA ESPECIAL (misma familia) -> NO se rechaza por combustible',
        NOT (v_est = 'RECHAZADA' AND v_msg LIKE '%COMBUSTIBLE_NO_COINCIDE%'), v_est || ' ' || v_msg);

    -- la cotizacion tambien lo rechaza
    PKG_API.cotizar_venta(2, d_gas, 'T-3101', 'YT-92', 20, 1, v_est, v_msg, v_n, v_m, v_ant, c);
    res('T-10', 'cotizar auto DIESEL con GASOLINA -> RECHAZADA con el codigo en el mensaje',
        v_est = 'RECHAZADA' AND v_msg LIKE '%COMBUSTIBLE_NO_COINCIDE%', v_est || ' ' || v_msg);

    -- bidon: no tiene vehiculo, no se valida familia
    PKG_API.registrar_venta(2, d_gas, 'T-3101', NULL, 5, 1, NULL, v_est, v_msg, v_id, v_id2, v_al);
    res('T-11', 'venta en bidon no se rechaza por combustible', NOT (v_est = 'RECHAZADA' AND v_msg LIKE '%COMBUSTIBLE_NO_COINCIDE%'), v_est || ' ' || v_msg);

    DBMS_OUTPUT.PUT_LINE('=== RESUMEN: ' || v_ok || ' OK, ' || v_fail || ' FALLAS ===');
    ROLLBACK;
EXCEPTION WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('ERROR NO CONTROLADO: ' || SQLERRM);
    DBMS_OUTPUT.PUT_LINE(DBMS_UTILITY.FORMAT_ERROR_BACKTRACE);
    ROLLBACK;
END;
/
