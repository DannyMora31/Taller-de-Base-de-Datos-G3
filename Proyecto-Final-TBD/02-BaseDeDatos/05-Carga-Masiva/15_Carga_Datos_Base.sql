-- ============================================================================
-- 15_Carga_Datos_Base.sql   (ejecutar conectado como COMB)
-- Carga masiva - PARTE A: datos base.
--   * Historial de reglas: las reglas de 03 empiezan el 2026-12-01; se mueven al
--     2026-06-02 (26 semanas antes) para cubrir los 6 meses de operaciones.
--   * Precios internacionales diarios 2026-06-02 .. 2026-12-17 (5 combustibles).
--   * 20 estaciones nuevas (total 22) con surtidores, dispensadores y existencias.
--   * 2 plantas nuevas, 3 empresas, 8 conductores y 8 cisternas.
-- REQUISITO: ejecutar ANTES los scripts 05 y 13 (dependen de las fechas de 03).
-- Despues de esta carga NO volver a ejecutar 05 ni 13.
-- Es repetible: cada bloque detecta si ya se cargo y no duplica.
-- ============================================================================
SET SERVEROUTPUT ON
SET DEFINE OFF


-- 1. Reglas: vigencia desde 2026-06-02 (bloques de 7 dias alineados con el 12-01)
UPDATE regla_precio SET fecha_inicio = DATE '2026-06-02';
UPDATE regla_cupo   SET fecha_inicio = DATE '2026-06-02';
UPDATE regla_bidon  SET fecha_inicio = DATE '2026-06-02';
COMMIT;

-- 2. Precios internacionales diarios (caminata aleatoria reproducible)
DECLARE
    TYPE t_num IS TABLE OF NUMBER INDEX BY PLS_INTEGER;
    v_base t_num;
    v_usd  NUMBER;
    v_tc   CONSTANT NUMBER := 6.96;
BEGIN
    DBMS_RANDOM.SEED(2026);
    v_base(1) := 1.25; v_base(2) := 1.50; v_base(3) := 1.75; v_base(4) := 1.40; v_base(5) := 0.40;
    FOR c IN 1 .. 5 LOOP
        v_usd := v_base(c);
        FOR d IN 0 .. (DATE '2026-12-17' - DATE '2026-06-02') LOOP
            v_usd := GREATEST(v_base(c) * 0.8, LEAST(v_base(c) * 1.25,
                              v_usd + (DBMS_RANDOM.VALUE - 0.5) * 0.02 * v_base(c)));
            INSERT INTO precio_diario_referencia
                   (id_combustible, fecha, tipo_cambio_dolar, precio_internacional_usd, precio_internacional_bs)
            SELECT c, DATE '2026-06-02' + d, v_tc, ROUND(v_usd, 4), ROUND(v_usd * v_tc, 4)
              FROM dual
             WHERE NOT EXISTS (SELECT 1 FROM precio_diario_referencia p
                                WHERE p.id_combustible = c AND p.fecha = DATE '2026-06-02' + d);
        END LOOP;
    END LOOP;
    COMMIT;
END;
/

-- 3. Plantas, empresas, conductores, cisternas
DECLARE
    v_id_planta NUMBER;
    v_id_emp    NUMBER;
    v_id_cond   NUMBER;
    v_ci        VARCHAR2(25);
    v_x         NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_x FROM planta_almacenamiento;
    IF v_x > 1 THEN DBMS_OUTPUT.PUT_LINE('Bloque 3 ya cargado, se omite.'); RETURN; END IF;
    FOR p IN 1 .. 2 LOOP
        INSERT INTO planta_almacenamiento (nombre, ubicacion, capacidad_maxima)
        VALUES (CASE p WHEN 1 THEN 'PLANTA VALLE ALTO' ELSE 'PLANTA PALMASOLA' END,
                CASE p WHEN 1 THEN 'Cochabamba' ELSE 'Santa Cruz' END, 4000000)
        RETURNING id_planta INTO v_id_planta;
        FOR c IN 1 .. 5 LOOP
            INSERT INTO existencia_planta (id_planta, id_combustible, cantidad_disponible)
            VALUES (v_id_planta, c, 1500000);
        END LOOP;
    END LOOP;
    -- existencias de la planta 1 para combustibles 2,3,5
    FOR c IN 2 .. 5 LOOP
        IF c <> 4 THEN
            INSERT INTO existencia_planta (id_planta, id_combustible, cantidad_disponible) VALUES (1, c, 1000000);
        END IF;
    END LOOP;

    FOR e IN 1 .. 3 LOOP
        INSERT INTO empresa_transporte (nombre, nit, telefono)
        VALUES ('TRANSPORTE COMBUSTIBLES ' || e, '30' || LPAD(e, 8, '0'), '2' || LPAD(e, 7, '0'));
    END LOOP;

    FOR k IN 1 .. 8 LOOP
        v_ci := '3100' || LPAD(k, 3, '0');
        INSERT INTO persona (ci, nombre, apellido, telefono, huella_digital)
        VALUES (v_ci, 'CONDUCTOR' || k, 'CISTERNA', '7100' || LPAD(k, 4, '0'), UTL_RAW.CAST_TO_RAW('HUELLA-' || v_ci));
        INSERT INTO conductor (licencia, ci) VALUES ('LIC-' || v_ci, v_ci) RETURNING id_conductor INTO v_id_cond;
        SELECT MIN(id_empresa) + MOD(k, 3) INTO v_id_emp FROM empresa_transporte;
        INSERT INTO cisterna (placa_cisterna, id_empresa, id_conductor, capacidad_combustible, unidad_medida)
        VALUES ('CIS-' || LPAD(k + 2, 3, '0'), v_id_emp, v_id_cond, 30000, 'LITRO');
    END LOOP;
    COMMIT;
END;
/

-- 4. Estaciones nuevas (20): cada una con 1 surtidor LIQUIDO (4 mangueras) y 1 de GNV
DECLARE
    TYPE t_txt IS TABLE OF VARCHAR2(60);
    v_ciudad t_txt := t_txt('COCHABAMBA','COCHABAMBA','LA PAZ','EL ALTO','SANTA CRUZ','SANTA CRUZ','SANTA CRUZ',
                            'ORURO','POTOSI','SUCRE','TARIJA','TRINIDAD','COBIJA','QUILLACOLLO','SACABA',
                            'MONTERO','YACUIBA','LLALLAGUA','CAMIRI','COCHABAMBA');
    v_depto  t_txt := t_txt('COCHABAMBA','COCHABAMBA','LA PAZ','LA PAZ','SANTA CRUZ','SANTA CRUZ','SANTA CRUZ',
                            'ORURO','POTOSI','CHUQUISACA','TARIJA','BENI','PANDO','COCHABAMBA','COCHABAMBA',
                            'SANTA CRUZ','TARIJA','POTOSI','SANTA CRUZ','COCHABAMBA');
    v_lat    NUMBER;
    v_lon    NUMBER;
    v_est    NUMBER;
    v_surt   NUMBER;
    v_surt_g NUMBER;
    v_x      NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_x FROM estacion_servicio;
    IF v_x > 2 THEN DBMS_OUTPUT.PUT_LINE('Bloque 4 ya cargado, se omite.'); RETURN; END IF;
    DBMS_RANDOM.SEED(7);
    FOR i IN 1 .. 20 LOOP
        v_lat := -17.4 + (DBMS_RANDOM.VALUE - 0.5) * 6;
        v_lon := -65.5 + (DBMS_RANDOM.VALUE - 0.5) * 6;
        INSERT INTO estacion_servicio (nombre, direccion, ciudad, departamento, latitud, longitud)
        VALUES ('ESTACION ' || LPAD(i + 2, 2, '0') || ' ' || v_ciudad(i), 'Av. Principal ' || (100 * i),
                v_ciudad(i), v_depto(i), ROUND(v_lat, 6), ROUND(v_lon, 6))
        RETURNING id_estacion INTO v_est;

        INSERT INTO surtidor (id_estacion, capacidad_maxima) VALUES (v_est, 40000) RETURNING id_surtidor INTO v_surt;
        INSERT INTO surtidor (id_estacion, capacidad_maxima) VALUES (v_est, NULL)  RETURNING id_surtidor INTO v_surt_g;

        INSERT INTO dispensador (id_surtidor, id_combustible, numero_manguera) VALUES (v_surt, 1, 'M1');
        INSERT INTO dispensador (id_surtidor, id_combustible, numero_manguera) VALUES (v_surt, 2, 'M2');
        INSERT INTO dispensador (id_surtidor, id_combustible, numero_manguera) VALUES (v_surt, 3, 'M3');
        INSERT INTO dispensador (id_surtidor, id_combustible, numero_manguera) VALUES (v_surt, 4, 'M4');
        INSERT INTO dispensador (id_surtidor, id_combustible, numero_manguera) VALUES (v_surt_g, 5, 'M1');
    END LOOP;
    COMMIT;
END;
/

-- 5. Existencias iniciales de TODOS los surtidores (medicion 2026-06-01 23:00)
INSERT INTO existencia_surtidor (id_surtidor, id_combustible, cantidad_disponible, fecha_actualizacion)
SELECT DISTINCT d.id_surtidor, d.id_combustible,
       CASE WHEN c.grupo = 'GAS' THEN 5000 ELSE 20000 END,
       TIMESTAMP '2026-06-01 23:00:00'
  FROM dispensador d JOIN combustible c ON c.id_combustible = d.id_combustible
 WHERE NOT EXISTS (SELECT 1 FROM existencia_surtidor e WHERE e.id_surtidor = d.id_surtidor
                      AND e.id_combustible = d.id_combustible AND e.fecha_actualizacion = TIMESTAMP '2026-06-01 23:00:00');
COMMIT;

-- 6. Usuarios operativos: un CAJERO por estacion (salvo la 1, que ya tiene cajero1)
--    y un RESP_DESPACHO por planta nueva. Clave de ejemplo NO real (no pueden iniciar sesion).
DECLARE
    v_ci VARCHAR2(25);
    v_x  NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_x FROM usuario_sistema;
    IF v_x > 5 THEN DBMS_OUTPUT.PUT_LINE('Bloque 6 ya cargado, se omite.'); RETURN; END IF;
    FOR e IN (SELECT id_estacion FROM estacion_servicio WHERE id_estacion > 1 ORDER BY id_estacion) LOOP
        v_ci := '3200' || LPAD(e.id_estacion, 3, '0');
        INSERT INTO persona (ci, nombre, apellido, telefono, huella_digital)
        VALUES (v_ci, 'CAJERO' || e.id_estacion, 'ESTACION', '7200' || LPAD(e.id_estacion, 4, '0'),
                UTL_RAW.CAST_TO_RAW('HUELLA-' || v_ci));
        INSERT INTO usuario_sistema (ci, nombre_usuario, clave_hash, rol, id_estacion, id_planta)
        VALUES (v_ci, 'cajero_e' || LPAD(e.id_estacion, 2, '0'), 'HASH_EJEMPLO_NO_REAL:SALT:CAJERO', 'CAJERO', e.id_estacion, NULL);
    END LOOP;
    FOR p IN (SELECT id_planta FROM planta_almacenamiento WHERE id_planta > 1 ORDER BY id_planta) LOOP
        v_ci := '3300' || LPAD(p.id_planta, 3, '0');
        INSERT INTO persona (ci, nombre, apellido, telefono, huella_digital)
        VALUES (v_ci, 'DESPACHO' || p.id_planta, 'PLANTA', '7300' || LPAD(p.id_planta, 4, '0'),
                UTL_RAW.CAST_TO_RAW('HUELLA-' || v_ci));
        INSERT INTO usuario_sistema (ci, nombre_usuario, clave_hash, rol, id_estacion, id_planta)
        VALUES (v_ci, 'despacho_p' || LPAD(p.id_planta, 2, '0'), 'HASH_EJEMPLO_NO_REAL:SALT:DESPACHO', 'RESP_DESPACHO', NULL, p.id_planta);
    END LOOP;
    COMMIT;
END;
/

PROMPT === VERIFICACION PARTE A (esperado: estaciones 22, surtidores 44, dispensadores 108, plantas 3, cisternas 10, usuarios 5+21+2=28) ===
SELECT 'ESTACION_SERVICIO' tabla, COUNT(*) filas FROM estacion_servicio
UNION ALL SELECT 'SURTIDOR', COUNT(*) FROM surtidor
UNION ALL SELECT 'DISPENSADOR', COUNT(*) FROM dispensador
UNION ALL SELECT 'EXISTENCIA_SURTIDOR', COUNT(*) FROM existencia_surtidor
UNION ALL SELECT 'PLANTA_ALMACENAMIENTO', COUNT(*) FROM planta_almacenamiento
UNION ALL SELECT 'CISTERNA', COUNT(*) FROM cisterna
UNION ALL SELECT 'USUARIO_SISTEMA', COUNT(*) FROM usuario_sistema
UNION ALL SELECT 'PRECIO_DIARIO_REFERENCIA', COUNT(*) FROM precio_diario_referencia;
