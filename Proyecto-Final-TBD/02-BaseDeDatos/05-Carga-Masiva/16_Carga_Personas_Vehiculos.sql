-- ============================================================================
-- 16_Carga_Personas_Vehiculos.sql   (ejecutar conectado como COMB, despues de 15)
-- Carga masiva - PARTE B1: 1.100 personas (con huella) y 1.650 vehiculos con su
-- registro RUAT (marca, modelo, anio, tanque, servicio, combustible).
-- Escenarios incluidos: propietarios con 2 o 3 vehiculos; 15 vehiculos cuyo
-- propietario en RUAT difiere del registrado (alerta PROPIETARIO_NO_COINCIDE).
-- Datos sinteticos y reproducibles (DBMS_RANDOM con semilla fija).
-- ============================================================================
SET SERVEROUTPUT ON
SET DEFINE OFF

DECLARE
    TYPE t_txt IS TABLE OF VARCHAR2(40);
    v_nom  t_txt := t_txt('CARLOS','MARIA','LUIS','ANA','PEDRO','ROSA','JORGE','ELENA','SOFIA','DIEGO','LAURA','MARCO',
                          'JUAN','CARMEN','JOSE','LUCIA','MIGUEL','PATRICIA','RICARDO','VERONICA','FERNANDO','GABRIELA',
                          'ALVARO','MONICA','HUGO','SANDRA','RAUL','DANIELA','OSCAR','CLAUDIA');
    v_ape  t_txt := t_txt('MAMANI','QUISPE','FLORES','ROJAS','CHOQUE','VARGAS','CONDORI','GUTIERREZ','MENDOZA','TICONA',
                          'PEREDO','CALLE','CRUZ','TORREZ','SANCHEZ','RAMIREZ','ARCE','LOPEZ','GARCIA','PAREDES',
                          'COLQUE','APAZA','HUANCA','CALLISAYA','LIMACHI','VILLCA','ROMERO','SALAZAR','AGUILAR','SOLIZ');
    v_aut  t_txt := t_txt('TOYOTA','NISSAN','SUZUKI','KIA','HYUNDAI','HONDA','MAZDA','CHEVROLET','FORD','VOLKSWAGEN');
    v_mod  t_txt := t_txt('COROLLA','SENTRA','SWIFT','RIO','ACCENT','CIVIC','MAZDA3','SPARK','FIESTA','GOLF');
    v_mot  t_txt := t_txt('HONDA','YAMAHA','SUZUKI','BAJAJ','KTM');
    v_mmo  t_txt := t_txt('CG 150','FZ 150','GN 125','PULSAR 180','DUKE 200');
    v_cam  t_txt := t_txt('VOLVO','SCANIA','MERCEDES','HINO','ISUZU');
    v_cmo  t_txt := t_txt('FH 440','R 450','ACTROS','500','FVR');
    c_pers CONSTANT PLS_INTEGER := 1100;
    c_veh  CONSTANT PLS_INTEGER := 1650;
    v_n    NUMBER;
    v_ci   VARCHAR2(25);
    v_ci2  VARCHAR2(25);
    v_placa VARCHAR2(20);
    v_tipo  NUMBER; v_serv NUMBER; v_comb NUMBER; v_tanque NUMBER; v_i NUMBER;
    v_marca VARCHAR2(40); v_modelo VARCHAR2(40);
    v_r     NUMBER;
    v_nombre VARCHAR2(100); v_apellido VARCHAR2(100); v_tel VARCHAR2(30);
BEGIN
    SELECT COUNT(*) INTO v_n FROM persona WHERE ci LIKE '20%' AND LENGTH(ci) = 7;
    IF v_n > 0 THEN
        RAISE_APPLICATION_ERROR(-20999, 'Las personas ya fueron cargadas. No se repite.');
    END IF;
    DBMS_RANDOM.SEED(1100);

    FOR i IN 1 .. c_pers LOOP
        v_ci := TO_CHAR(2000000 + i);
        v_nombre   := v_nom(1 + MOD(i * 7, v_nom.COUNT));
        v_apellido := v_ape(1 + TRUNC(DBMS_RANDOM.VALUE(0, v_ape.COUNT))) || ' ' || v_ape(1 + MOD(i, v_ape.COUNT));
        v_tel      := '7' || LPAD(TRUNC(DBMS_RANDOM.VALUE(0, 10000000)), 7, '0');
        INSERT INTO persona (ci, nombre, apellido, telefono, correo, direccion, huella_digital)
        VALUES (v_ci, v_nombre, v_apellido, v_tel,
                'usuario' || i || '@correo.test',
                'Zona ' || (1 + MOD(i, 40)) || ', calle ' || (1 + MOD(i * 3, 90)),
                UTL_RAW.CAST_TO_RAW('HUELLA-' || v_ci));
    END LOOP;
    COMMIT;

    FOR k IN 1 .. c_veh LOOP
        -- propietario: los primeros 1.100 vehiculos uno por persona, el resto al azar (varios por persona)
        IF k <= c_pers THEN v_i := k; ELSE v_i := 1 + TRUNC(DBMS_RANDOM.VALUE(0, c_pers)); END IF;
        v_ci := TO_CHAR(2000000 + v_i);
        v_placa := LPAD(100 + k, 4, '0') || CHR(65 + MOD(k, 26)) || CHR(65 + MOD(TRUNC(k / 26), 26)) || CHR(65 + MOD(TRUNC(k / 676), 26));

        v_r := DBMS_RANDOM.VALUE;
        IF v_r < 0.68 THEN
            v_tipo := 1; v_serv := CASE WHEN DBMS_RANDOM.VALUE < 0.15 THEN 2 ELSE 1 END;
            v_marca := v_aut(1 + TRUNC(DBMS_RANDOM.VALUE(0, v_aut.COUNT)));
            v_modelo := v_mod(1 + TRUNC(DBMS_RANDOM.VALUE(0, v_mod.COUNT)));
            v_tanque := TRUNC(DBMS_RANDOM.VALUE(35, 71));
            v_r := DBMS_RANDOM.VALUE;
            v_comb := CASE WHEN v_r < 0.52 THEN 1 WHEN v_r < 0.64 THEN 2 WHEN v_r < 0.70 THEN 3
                           WHEN v_r < 0.85 THEN 4 ELSE 5 END;
        ELSIF v_r < 0.90 THEN
            v_tipo := 2; v_serv := 1;
            v_marca := v_mot(1 + TRUNC(DBMS_RANDOM.VALUE(0, v_mot.COUNT)));
            v_modelo := v_mmo(1 + TRUNC(DBMS_RANDOM.VALUE(0, v_mmo.COUNT)));
            v_tanque := TRUNC(DBMS_RANDOM.VALUE(8, 17));
            v_comb := CASE WHEN DBMS_RANDOM.VALUE < 0.92 THEN 1 ELSE 2 END;
        ELSE
            v_tipo := 3; v_serv := 2;
            v_marca := v_cam(1 + TRUNC(DBMS_RANDOM.VALUE(0, v_cam.COUNT)));
            v_modelo := v_cmo(1 + TRUNC(DBMS_RANDOM.VALUE(0, v_cmo.COUNT)));
            v_tanque := TRUNC(DBMS_RANDOM.VALUE(150, 401));
            v_comb := 4;
        END IF;

        INSERT INTO vehiculo (placa_vehiculo, ci, id_tipo_vehiculo) VALUES (v_placa, v_ci, v_tipo);

        -- escenario: 15 vehiculos con propietario distinto en RUAT (traspaso no registrado)
        v_ci2 := v_ci;
        IF k > c_pers AND k <= c_pers + 15 THEN
            v_ci2 := TO_CHAR(2000000 + 1 + MOD(v_i + 100, c_pers));
        END IF;

        INSERT INTO ruat (placa_vehiculo, marca, modelo, anio, capacidad_tanque, id_tipo_servicio, ci_propietario, id_combustible)
        VALUES (v_placa, v_marca, v_modelo, TRUNC(DBMS_RANDOM.VALUE(2005, 2026)), v_tanque, v_serv, v_ci2, v_comb);
    END LOOP;
    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Personas y vehiculos cargados.');
END;
/

PROMPT === VERIFICACION PARTE B1 (esperado: PERSONA >= 1.100+12+21+2+8+..., VEHICULO 1.656, RUAT 1.656) ===
SELECT 'PERSONA' tabla, COUNT(*) filas FROM persona
UNION ALL SELECT 'PERSONA ciudadanos nuevos', COUNT(*) FROM persona WHERE LENGTH(ci) = 7 AND ci LIKE '20%'
UNION ALL SELECT 'VEHICULO', COUNT(*) FROM vehiculo
UNION ALL SELECT 'RUAT', COUNT(*) FROM ruat
UNION ALL SELECT 'RUAT con propietario distinto', COUNT(*) FROM ruat r JOIN vehiculo v ON v.placa_vehiculo = r.placa_vehiculo WHERE v.ci <> r.ci_propietario;

SELECT id_tipo_vehiculo, COUNT(*) vehiculos FROM vehiculo GROUP BY id_tipo_vehiculo ORDER BY 1;
SELECT id_combustible, COUNT(*) vehiculos FROM ruat GROUP BY id_combustible ORDER BY 1;
