-- ============================================================================
-- 17_Carga_Operaciones.sql   (ejecutar conectado como COMB, despues de 15 y 16)
-- Carga masiva - PARTE C: ventas y despachos de 28 semanas (2026-06-02 .. 2026-12-14).
-- Todo se registra con PKG_OPERACIONES (reglas de cupo, precio, alertas y
-- auditoria reales), no con INSERT directos.
--
-- COMO EJECUTARLO (por tramos, para controlar el tiempo):
--   Tramo 1: sem_ini = 0   sem_fin = 6
--   Tramo 2: sem_ini = 7   sem_fin = 13
--   Tramo 3: sem_ini = 14  sem_fin = 20
--   Tramo 4: sem_ini = 21  sem_fin = 27
-- Edite SOLO las dos lineas DEFINE de abajo, ejecute con F5 y espere el resumen.
-- Los tramos deben ir EN ORDEN. Un tramo ya cargado no se repite (se detiene).
--
-- LIMITACION CONOCIDA (detectada el 2026-12-17, sin cambio de logica):
--   El reabastecimiento de GNV por gasoducto envia un volumen FIJO de 6000 cada semana
--   (ver procedimiento REPONER). A diferencia de los combustibles liquidos, no se calcula
--   la reposicion hasta un tope. Con 28 semanas cada estacion recibio 168000 de GNV frente
--   a unas 8000 vendidas, por lo que la existencia estimada de GNV queda sobreestimada
--   (~165000). No afecta cupos, alertas, ventas ni combustibles liquidos. Las cifras de
--   despachos incluyen ese volumen de GNV (unos 3,7 millones). Se decidio no modificar los
--   despachos ya registrados (estan auditados) y declarar la limitacion en los informes.
--   Si esta carga se repite, calcular la reposicion de GNV como en LIQUIDO:
--     v_q := FLOOR((6000 - existencia_estimada) / 100) * 100;  (solo si v_q >= 500)
-- ============================================================================
SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE ON
DEFINE sem_ini = 0
DEFINE sem_fin = 6

-- Indices de soporte (necesarios para que 55.000 operaciones se carguen en minutos).
-- El script 19 los vuelve INVISIBLES para medir el rendimiento SIN indices.
DECLARE
    PROCEDURE crear(p_sql VARCHAR2) IS
    BEGIN
        EXECUTE IMMEDIATE p_sql;
    EXCEPTION WHEN OTHERS THEN
        IF SQLCODE NOT IN (-955, -1408) THEN RAISE; END IF;   -- ya existe
    END;
BEGIN
    crear('CREATE INDEX IDX_VENTA_CI_FECHA ON VENTA (CI_COMPRADOR, FECHA_HORA)');
    crear('CREATE INDEX IDX_VENTA_DISP_FECHA ON VENTA (ID_DISPENSADOR, FECHA_HORA)');
    crear('CREATE INDEX IDX_DESP_SURT_COMB_FECHA ON DESPACHO (ID_SURTIDOR, ID_COMBUSTIBLE, FECHA_HORA)');
END;
/

DECLARE
    c_sem_ini CONSTANT PLS_INTEGER := &sem_ini;
    c_sem_fin CONSTANT PLS_INTEGER := &sem_fin;
    c_inicio  CONSTANT DATE := DATE '2026-06-02';

    TYPE t_veh  IS RECORD (placa VARCHAR2(20), ci VARCHAR2(25), comb NUMBER, tanque NUMBER);
    TYPE t_vehs IS TABLE OF t_veh INDEX BY PLS_INTEGER;
    TYPE t_ids  IS TABLE OF NUMBER INDEX BY PLS_INTEGER;
    TYPE t_ids_f IS TABLE OF t_ids INDEX BY PLS_INTEGER;
    TYPE t_cnt  IS TABLE OF PLS_INTEGER INDEX BY VARCHAR2(60);

    v_veh   t_vehs;     -- vehiculos normales
    v_mis   t_vehs;     -- vehiculos con propietario RUAT distinto
    v_disp  t_ids_f;    -- dispensadores por combustible
    v_vacio t_ids;
    v_d_est t_ids;      -- dispensador -> estacion
    v_u_est t_ids;      -- estacion -> usuario cajero
    v_u_pla t_ids;      -- planta -> usuario despacho
    v_cnt   t_cnt;      -- contadores por resultado

    v_n_pla PLS_INTEGER;
    v_ops   PLS_INTEGER := 0;
    v_dia   DATE;
    v_ndia  PLS_INTEGER;
    v_paso  NUMBER;
    v_min   NUMBER;
    v_ts    TIMESTAMP;
    v_r     NUMBER;
    v_k     PLS_INTEGER;
    v_disp1 NUMBER;
    v_disp2 NUMBER;
    v_qty   NUMBER;
    v_ci    VARCHAR2(25);
    v_comb  NUMBER;
    v_existe NUMBER;

    FUNCTION rnd(p_n NUMBER) RETURN PLS_INTEGER IS
    BEGIN RETURN 1 + TRUNC(DBMS_RANDOM.VALUE(0, p_n)); END;

    PROCEDURE contar(p_clave VARCHAR2) IS
    BEGIN
        IF v_cnt.EXISTS(p_clave) THEN v_cnt(p_clave) := v_cnt(p_clave) + 1; ELSE v_cnt(p_clave) := 1; END IF;
    END;

    FUNCTION disp_de(p_comb NUMBER, p_excluir NUMBER DEFAULT NULL) RETURN NUMBER IS
        v_id NUMBER;
    BEGIN
        LOOP
            v_id := v_disp(p_comb)(rnd(v_disp(p_comb).COUNT));
            EXIT WHEN p_excluir IS NULL OR v_id <> p_excluir OR v_disp(p_comb).COUNT = 1;
        END LOOP;
        RETURN v_id;
    END;

    PROCEDURE vender(p_disp NUMBER, p_ci VARCHAR2, p_placa VARCHAR2, p_qty NUMBER, p_huella NUMBER, p_ts TIMESTAMP) IS
        v_est VARCHAR2(30); v_msg VARCHAR2(500); v_v1 NUMBER; v_v2 NUMBER;
    BEGIN
        PKG_OPERACIONES.registrar_venta(v_u_est(v_d_est(p_disp)), p_disp, p_ci, p_placa, ROUND(p_qty, 2),
                                        p_huella, p_ts, v_est, v_msg, v_v1, v_v2);
        contar('VENTA ' || v_est);
        v_ops := v_ops + 1;
    EXCEPTION WHEN OTHERS THEN
        contar('VENTA ERROR ' || SQLCODE);
        v_ops := v_ops + 1;
    END;

    PROCEDURE reponer(p_dia DATE) IS
        v_ts_d TIMESTAMP := CAST(p_dia AS TIMESTAMP) + INTERVAL '5' HOUR;
        v_est  VARCHAR2(30); v_msg VARCHAR2(500); v_id NUMBER;
        v_ex   NUMBER; v_q NUMBER; v_pl NUMBER; v_cis VARCHAR2(20);
        v_seg  PLS_INTEGER := 0;
    BEGIN
        FOR s IN (SELECT DISTINCT d.id_surtidor, d.id_combustible, c.grupo, su.capacidad_maxima
                    FROM dispensador d
                    JOIN combustible c  ON c.id_combustible = d.id_combustible
                    JOIN surtidor su    ON su.id_surtidor = d.id_surtidor
                   ORDER BY d.id_surtidor, d.id_combustible) LOOP
            v_seg := v_seg + 1;
            v_ts_d := CAST(p_dia AS TIMESTAMP) + INTERVAL '5' HOUR + NUMTODSINTERVAL(v_seg * 7, 'SECOND');
            v_pl := rnd(v_n_pla);
            IF s.grupo = 'LIQUIDO' THEN
                v_ex := PKG_OPERACIONES.existencia_estimada(s.id_surtidor, s.id_combustible, v_ts_d);
                v_q  := FLOOR((25000 - v_ex) / 100) * 100;
                IF v_q >= 2000 THEN
                    v_cis := 'CIS-' || LPAD(rnd(10), 3, '0');
                    PKG_OPERACIONES.registrar_despacho(v_u_pla(v_pl), v_pl, v_cis, s.id_surtidor, s.id_combustible,
                                                       LEAST(v_q, 30000), v_ts_d, v_est, v_msg, v_id);
                    contar('DESPACHO ' || v_est);
                END IF;
            ELSE  -- GNV por gasoducto (sin cisterna)
                -- OJO: volumen fijo semanal (ver LIMITACION CONOCIDA al inicio del archivo)
                PKG_OPERACIONES.registrar_despacho(v_u_pla(v_pl), v_pl, NULL, s.id_surtidor, s.id_combustible,
                                                   6000, v_ts_d, v_est, v_msg, v_id);
                contar('DESPACHO ' || v_est);
            END IF;
        END LOOP;
        -- Escenario anomalo semanal: despacho que supera la capacidad del surtidor (debe ser RECHAZADA)
        PKG_OPERACIONES.registrar_despacho(v_u_pla(1), 1, 'CIS-001', 1, 1, 41000,
                                           CAST(p_dia AS TIMESTAMP) + INTERVAL '5' HOUR + INTERVAL '59' MINUTE,
                                           v_est, v_msg, v_id);
        contar('DESPACHO ' || v_est || ' (escenario capacidad)');
    EXCEPTION WHEN OTHERS THEN
        contar('DESPACHO ERROR ' || SQLCODE);
    END;

BEGIN
    -- Proteccion contra repeticion de un tramo
    SELECT COUNT(*) INTO v_existe FROM venta
     WHERE fecha_hora >= CAST(c_inicio + 7 * c_sem_ini AS TIMESTAMP)
       AND fecha_hora <  CAST(c_inicio + 7 * (c_sem_fin + 1) AS TIMESTAMP)
       AND LENGTH(ci_comprador) = 7 AND ci_comprador LIKE '20%';
    IF v_existe > 0 THEN
        RAISE_APPLICATION_ERROR(-20999, 'Este tramo ya tiene ventas cargadas (' || v_existe || '). No se repite.');
    END IF;

    -- Catalogos en memoria
    FOR r IN (SELECT v.placa_vehiculo placa, v.ci, ru.ci_propietario, ru.id_combustible comb, ru.capacidad_tanque tanque
                FROM vehiculo v JOIN ruat ru ON ru.placa_vehiculo = v.placa_vehiculo
               WHERE LENGTH(v.ci) = 7 AND v.ci LIKE '20%' ORDER BY v.placa_vehiculo) LOOP
        IF r.ci = r.ci_propietario THEN
            v_veh(v_veh.COUNT + 1).placa := r.placa; v_veh(v_veh.COUNT).ci := r.ci;
            v_veh(v_veh.COUNT).comb := r.comb;       v_veh(v_veh.COUNT).tanque := r.tanque;
        ELSE
            v_mis(v_mis.COUNT + 1).placa := r.placa; v_mis(v_mis.COUNT).ci := r.ci;
            v_mis(v_mis.COUNT).comb := r.comb;       v_mis(v_mis.COUNT).tanque := r.tanque;
        END IF;
    END LOOP;
    FOR c IN 1 .. 5 LOOP v_disp(c) := v_vacio; END LOOP;
    FOR r IN (SELECT d.id_dispensador, d.id_combustible, s.id_estacion
                FROM dispensador d JOIN surtidor s ON s.id_surtidor = d.id_surtidor ORDER BY d.id_dispensador) LOOP
        v_disp(r.id_combustible)(v_disp(r.id_combustible).COUNT + 1) := r.id_dispensador;
        v_d_est(r.id_dispensador) := r.id_estacion;
    END LOOP;
    FOR r IN (SELECT id_estacion, MIN(id_usuario) id_usr FROM usuario_sistema WHERE rol = 'CAJERO' GROUP BY id_estacion) LOOP
        v_u_est(r.id_estacion) := r.id_usr;
    END LOOP;
    FOR r IN (SELECT id_planta, MIN(id_usuario) id_usr FROM usuario_sistema WHERE rol = 'RESP_DESPACHO' GROUP BY id_planta) LOOP
        v_u_pla(r.id_planta) := r.id_usr;
    END LOOP;
    SELECT COUNT(*) INTO v_n_pla FROM planta_almacenamiento;
    DBMS_OUTPUT.PUT_LINE('Vehiculos normales: ' || v_veh.COUNT || ' | con propietario RUAT distinto: ' || v_mis.COUNT
                         || ' | estaciones con cajero: ' || v_u_est.COUNT);

    FOR w IN c_sem_ini .. c_sem_fin LOOP
        DBMS_RANDOM.SEED(5000 + w);            -- reproducible por semana
        reponer(c_inicio + 7 * w);
        COMMIT;
        FOR d IN 0 .. 6 LOOP
            v_dia  := c_inicio + 7 * w + d;
            v_ndia := TRUNC(DBMS_RANDOM.VALUE(240, 331));
            v_paso := 960 / v_ndia;             -- ventas repartidas entre 06:00 y 22:00
            FOR k IN 1 .. v_ndia LOOP
                v_min := 360 + (k - 1) * v_paso + DBMS_RANDOM.VALUE(0, v_paso * 0.9);
                v_ts  := CAST(v_dia AS TIMESTAMP) + NUMTODSINTERVAL(TRUNC(v_min * 60), 'SECOND');
                v_r   := DBMS_RANDOM.VALUE;

                IF v_r < 0.80 THEN                                   -- NORMAL: dueno carga su vehiculo
                    v_k := 1 + TRUNC(v_veh.COUNT * POWER(DBMS_RANDOM.VALUE, 1.4));
                    v_disp1 := disp_de(v_veh(v_k).comb);
                    vender(v_disp1, v_veh(v_k).ci, v_veh(v_k).placa,
                           v_veh(v_k).tanque * DBMS_RANDOM.VALUE(0.25, 0.9), 1, v_ts);
                ELSIF v_r < 0.84 THEN                                -- comprador distinto del propietario
                    v_k := rnd(v_veh.COUNT);
                    v_ci := TO_CHAR(2000000 + rnd(1100));
                    vender(disp_de(v_veh(v_k).comb), v_ci, v_veh(v_k).placa,
                           v_veh(v_k).tanque * DBMS_RANDOM.VALUE(0.25, 0.8), 1, v_ts);
                ELSIF v_r < 0.88 THEN                                -- carga mayor al tanque
                    v_k := rnd(v_veh.COUNT);
                    vender(disp_de(v_veh(v_k).comb), v_veh(v_k).ci, v_veh(v_k).placa,
                           v_veh(v_k).tanque * DBMS_RANDOM.VALUE(1.2, 1.8), 1, v_ts);
                ELSIF v_r < 0.92 THEN                                -- sin huella verificada
                    v_k := rnd(v_veh.COUNT);
                    vender(disp_de(v_veh(v_k).comb), v_veh(v_k).ci, v_veh(v_k).placa,
                           v_veh(v_k).tanque * DBMS_RANDOM.VALUE(0.25, 0.8), 0, v_ts);
                ELSIF v_r < 0.95 THEN                                -- venta en bidon (sin placa)
                    v_ci := TO_CHAR(2000000 + rnd(1100));
                    IF DBMS_RANDOM.VALUE < 0.05 THEN v_comb := 5; ELSE v_comb := rnd(4); END IF;
                    vender(disp_de(v_comb), v_ci, NULL, DBMS_RANDOM.VALUE(5, 75), 1, v_ts);
                ELSIF v_r < 0.97 THEN                                -- compras simultaneas (2 dispensadores en 2 min)
                    v_k := rnd(v_veh.COUNT);
                    v_disp1 := disp_de(v_veh(v_k).comb);
                    vender(v_disp1, v_veh(v_k).ci, v_veh(v_k).placa, v_veh(v_k).tanque * DBMS_RANDOM.VALUE(0.2, 0.4), 1, v_ts);
                    v_disp2 := disp_de(v_veh(v_k).comb, v_disp1);
                    vender(v_disp2, v_veh(v_k).ci, v_veh(v_k).placa, v_veh(v_k).tanque * DBMS_RANDOM.VALUE(0.2, 0.4), 1,
                           v_ts + INTERVAL '2' MINUTE);
                ELSE                                                  -- propietario RUAT distinto
                    IF v_mis.COUNT > 0 THEN
                        v_k := rnd(v_mis.COUNT);
                        vender(disp_de(v_mis(v_k).comb), v_mis(v_k).ci, v_mis(v_k).placa,
                               v_mis(v_k).tanque * DBMS_RANDOM.VALUE(0.25, 0.8), 1, v_ts);
                    END IF;
                END IF;
            END LOOP;
            COMMIT;
        END LOOP;
        DBMS_OUTPUT.PUT_LINE('Semana ' || w || ' (' || TO_CHAR(c_inicio + 7 * w, 'YYYY-MM-DD') || ') lista. Operaciones acumuladas del tramo: ' || v_ops);
    END LOOP;

    DBMS_OUTPUT.PUT_LINE('---- Resumen del tramo ' || c_sem_ini || '-' || c_sem_fin || ' ----');
    DECLARE v_c VARCHAR2(60) := v_cnt.FIRST;
    BEGIN
        WHILE v_c IS NOT NULL LOOP
            DBMS_OUTPUT.PUT_LINE(RPAD(v_c, 50) || v_cnt(v_c));
            v_c := v_cnt.NEXT(v_c);
        END LOOP;
    END;
END;
/

SELECT COUNT(*) AS ventas_totales FROM venta;
SELECT COUNT(*) AS alertas_totales FROM alerta;
