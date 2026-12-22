-- ============================================================================
-- 35_PKG_DASH.sql   (ejecutar como COMB, Ctrl+A y F5)
-- Paquete PKG_DASH: unica puerta por la que la interfaz lee las vistas del dashboard
-- gerencial (V_DASH_*). Solo lectura. Solo puede usarlo el rol SUPERVISOR_ANH.
-- Parte 1: crea el paquete y da EXECUTE a ROL_APP (el usuario USR_APP de la interfaz).
-- Parte 2: pruebas automaticas (no dejan datos; solo lectura).
-- Filtros (JSON, todos opcionales): desde, hasta (YYYY-MM-DD), id_estacion, id_tipo_vehiculo,
--   min_pct (ind. 1), min_vehiculos (ind. 3), estado, tipo_alerta, grupo, limite (maximo 50000).
-- Indicadores: CONSUMO_EXCESO, ACUM_24H, CONCENTRACION, BALANCE, AUTONOMIA,
--              VENTAS_PERIODO, ALERTAS, TEMPORAL, CRUZADO.
-- Requiere haber ejecutado 34_Vistas_Dashboard.sql. NO se pudo ejecutar al generarlo.
-- ============================================================================
SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF

CREATE OR REPLACE PACKAGE pkg_dash AS
    PROCEDURE consultar (
        p_id_usuario IN  NUMBER,
        p_indicador  IN  VARCHAR2,
        p_filtros    IN  VARCHAR2,
        p_cursor     OUT SYS_REFCURSOR
    );
END pkg_dash;
/

CREATE OR REPLACE PACKAGE BODY pkg_dash AS

    PROCEDURE consultar (
        p_id_usuario IN  NUMBER,
        p_indicador  IN  VARCHAR2,
        p_filtros    IN  VARCHAR2,
        p_cursor     OUT SYS_REFCURSOR
    ) IS
        v_rol    VARCHAR2(30);
        v_estado VARCHAR2(20);
        v_ind    VARCHAR2(30) := UPPER(TRIM(p_indicador));
        v_desde  DATE;
        v_hasta  DATE;     -- limite superior EXCLUSIVO (hasta + 1 dia)
        v_est    NUMBER;
        v_tipo   NUMBER;
        v_pct    NUMBER;
        v_minveh NUMBER;
        v_lim    NUMBER;
        v_estal  VARCHAR2(20);
        v_tipal  VARCHAR2(80);
        v_grupo  VARCHAR2(20);
    BEGIN
        -- 1. Sesion y rol (mismos codigos que PKG_API)
        IF p_id_usuario IS NULL THEN
            RAISE_APPLICATION_ERROR(-20100, 'Sesion no iniciada.');
        END IF;
        BEGIN
            SELECT rol, estado INTO v_rol, v_estado FROM usuario_sistema WHERE id_usuario = p_id_usuario;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20100, 'Sesion no valida.');
        END;
        IF v_estado <> 'ACTIVO' THEN
            RAISE_APPLICATION_ERROR(-20100, 'El usuario no esta activo.');
        END IF;
        IF v_rol <> 'SUPERVISOR_ANH' THEN
            RAISE_APPLICATION_ERROR(-20101, 'Acceso denegado: el dashboard gerencial es solo para el Supervisor ANH.');
        END IF;

        -- 2. Filtros
        IF p_filtros IS NOT NULL AND TRIM(p_filtros) IS NOT NULL AND p_filtros IS NOT JSON THEN
            RAISE_APPLICATION_ERROR(-20112, 'Los filtros deben ser un JSON valido.');
        END IF;
        IF p_filtros IS NOT NULL AND TRIM(p_filtros) IS NOT NULL THEN
            BEGIN
                v_desde  := TO_DATE(JSON_VALUE(p_filtros, '$.desde'), 'YYYY-MM-DD');
                v_hasta  := TO_DATE(JSON_VALUE(p_filtros, '$.hasta'), 'YYYY-MM-DD') + 1;
                v_est    := TO_NUMBER(JSON_VALUE(p_filtros, '$.id_estacion'));
                v_tipo   := TO_NUMBER(JSON_VALUE(p_filtros, '$.id_tipo_vehiculo'));
                v_pct    := TO_NUMBER(JSON_VALUE(p_filtros, '$.min_pct'));
                v_minveh := TO_NUMBER(JSON_VALUE(p_filtros, '$.min_vehiculos'));
                v_lim    := TO_NUMBER(JSON_VALUE(p_filtros, '$.limite'));
                v_estal  := UPPER(JSON_VALUE(p_filtros, '$.estado'));
                v_tipal  := UPPER(JSON_VALUE(p_filtros, '$.tipo_alerta'));
                v_grupo  := UPPER(JSON_VALUE(p_filtros, '$.grupo'));
            EXCEPTION WHEN OTHERS THEN
                RAISE_APPLICATION_ERROR(-20122, 'Valor de filtro invalido (fechas YYYY-MM-DD y numeros).');
            END;
        END IF;
        v_lim := LEAST(NVL(v_lim, 10000), 50000);

        -- 3. Indicadores
        IF v_ind = 'CONSUMO_EXCESO' THEN
            OPEN p_cursor FOR
                SELECT ci, persona, grupo, bloque_desde, bloque_hasta, cupo_esperado,
                       consumo_real_total, diferencia, pct_del_cupo
                  FROM v_dash_consumo_exceso
                 WHERE pct_del_cupo >= NVL(v_pct, 150)
                   AND (v_desde IS NULL OR bloque_hasta >= v_desde)
                   AND (v_hasta IS NULL OR bloque_desde < v_hasta)
                   AND (v_grupo IS NULL OR grupo = v_grupo)
                 ORDER BY pct_del_cupo DESC
                 FETCH FIRST v_lim ROWS ONLY;
        ELSIF v_ind = 'ACUM_24H' THEN
            OPEN p_cursor FOR
                SELECT placa_vehiculo, ci, fecha_hora, id_estacion, estacion, departamento,
                       id_tipo_vehiculo, categoria, capacidad_tanque, acum_24h, veces_tanque
                  FROM v_dash_acum_24h
                 WHERE (v_desde IS NULL OR fecha_hora >= v_desde)
                   AND (v_hasta IS NULL OR fecha_hora < v_hasta)
                   AND (v_est IS NULL OR id_estacion = v_est)
                   AND (v_tipo IS NULL OR id_tipo_vehiculo = v_tipo)
                 ORDER BY veces_tanque DESC, fecha_hora DESC
                 FETCH FIRST v_lim ROWS ONLY;
        ELSIF v_ind = 'CONCENTRACION' THEN
            OPEN p_cursor FOR
                SELECT mes, ci, persona, vehiculos_usados, nro_ventas, litros
                  FROM v_dash_concentracion
                 WHERE vehiculos_usados >= NVL(v_minveh, 2)
                   AND (v_desde IS NULL OR mes >= TRUNC(v_desde, 'MM'))
                   AND (v_hasta IS NULL OR mes < v_hasta)
                 ORDER BY litros DESC
                 FETCH FIRST v_lim ROWS ONLY;
        ELSIF v_ind = 'BALANCE' THEN
            OPEN p_cursor FOR
                SELECT id_estacion, estacion, departamento, id_combustible, combustible,
                       existencia_inicial, despachado, vendido, existencia_estimada, descuadre, descuadre_pct
                  FROM v_dash_balance
                 WHERE (v_est IS NULL OR id_estacion = v_est)
                 ORDER BY ABS(descuadre) DESC
                 FETCH FIRST v_lim ROWS ONLY;
        ELSIF v_ind = 'AUTONOMIA' THEN
            OPEN p_cursor FOR
                SELECT id_estacion, estacion, departamento, id_combustible, combustible,
                       existencia_estimada, litros_30d, ritmo_diario, dias_autonomia, nivel
                  FROM v_dash_autonomia
                 WHERE (v_est IS NULL OR id_estacion = v_est)
                 ORDER BY dias_autonomia ASC NULLS LAST
                 FETCH FIRST v_lim ROWS ONLY;
        ELSIF v_ind = 'VENTAS_PERIODO' THEN
            OPEN p_cursor FOR
                SELECT id_estacion, estacion, departamento, fecha_corte, ult_14, prev_14, variacion_pct, nivel
                  FROM v_dash_ventas_periodo
                 WHERE (v_est IS NULL OR id_estacion = v_est)
                 ORDER BY variacion_pct DESC NULLS LAST
                 FETCH FIRST v_lim ROWS ONLY;
        ELSIF v_ind = 'ALERTAS' THEN
            OPEN p_cursor FOR
                SELECT id_alerta, tipo_alerta, estado, fecha_hora, ci, placa_vehiculo,
                       id_estacion, estacion, alertas_de_la_persona, alertas_de_la_placa
                  FROM v_dash_alertas
                 WHERE (v_desde IS NULL OR fecha_hora >= v_desde)
                   AND (v_hasta IS NULL OR fecha_hora < v_hasta)
                   AND (v_est IS NULL OR id_estacion = v_est)
                   AND (v_estal IS NULL OR estado = v_estal)
                   AND (v_tipal IS NULL OR tipo_alerta = v_tipal)
                 ORDER BY fecha_hora DESC
                 FETCH FIRST v_lim ROWS ONLY;
        ELSIF v_ind = 'TEMPORAL' THEN
            OPEN p_cursor FOR
                SELECT dia, dia_semana, hora, tipo_alerta, alertas
                  FROM v_dash_temporal
                 WHERE (v_desde IS NULL OR dia >= v_desde)
                   AND (v_hasta IS NULL OR dia < v_hasta)
                   AND (v_tipal IS NULL OR tipo_alerta = v_tipal)
                 ORDER BY dia, hora
                 FETCH FIRST v_lim ROWS ONLY;
        ELSIF v_ind = 'CRUZADO' THEN
            OPEN p_cursor FOR
                SELECT placa_vehiculo, ci, categoria, id_tipo_vehiculo, fecha_anterior, fecha_actual,
                       id_estacion_anterior, estacion_anterior, id_estacion_actual, estacion_actual,
                       km, horas, velocidad_kmh
                  FROM v_dash_cruzado
                 WHERE (v_desde IS NULL OR fecha_actual >= v_desde)
                   AND (v_hasta IS NULL OR fecha_actual < v_hasta)
                   AND (v_est IS NULL OR id_estacion_actual = v_est OR id_estacion_anterior = v_est)
                   AND (v_tipo IS NULL OR id_tipo_vehiculo = v_tipo)
                 ORDER BY velocidad_kmh DESC
                 FETCH FIRST v_lim ROWS ONLY;
        ELSE
            RAISE_APPLICATION_ERROR(-20103, 'Indicador desconocido: ' || p_indicador || '.');
        END IF;
    END consultar;

END pkg_dash;
/

SHOW ERRORS PACKAGE PKG_DASH
SHOW ERRORS PACKAGE BODY PKG_DASH

GRANT EXECUTE ON pkg_dash TO rol_app;

SELECT object_name, object_type, status FROM user_objects WHERE object_name = 'PKG_DASH' ORDER BY object_type;

-- ============================================================================
-- PRUEBAS (solo lectura). Usuarios de 03: 1 admin1 | 2 cajero1 | 3 auditor1 | 4 supervisor1 | 5 despacho1
-- ============================================================================
DECLARE
    v_ok NUMBER := 0; v_fail NUMBER := 0;
    v_cod NUMBER; v_n NUMBER; v_n2 NUMBER;
    PROCEDURE res (p_id VARCHAR2, p_desc VARCHAR2, p_cond BOOLEAN, p_info VARCHAR2 DEFAULT NULL) IS
    BEGIN
        IF p_cond THEN v_ok := v_ok + 1; DBMS_OUTPUT.PUT_LINE('OK    ' || p_id || ' ' || p_desc);
        ELSE v_fail := v_fail + 1; DBMS_OUTPUT.PUT_LINE('FALLA ' || p_id || ' ' || p_desc || ' ' || p_info); END IF;
    END res;
    PROCEDURE con (p_uid NUMBER, p_ind VARCHAR2, p_fil VARCHAR2, p_cod OUT NUMBER, p_nf OUT NUMBER) IS
        c SYS_REFCURSOR; h NUMBER;
    BEGIN
        p_cod := 0; p_nf := NULL;
        pkg_dash.consultar(p_uid, p_ind, p_fil, c);
        h := DBMS_SQL.TO_CURSOR_NUMBER(c);
        p_nf := 0;
        WHILE DBMS_SQL.FETCH_ROWS(h) > 0 LOOP p_nf := p_nf + 1; END LOOP;
        DBMS_SQL.CLOSE_CURSOR(h);
    EXCEPTION WHEN OTHERS THEN p_cod := SQLCODE;
    END con;
BEGIN
    DBMS_OUTPUT.PUT_LINE('=== Pruebas PKG_DASH ===');
    -- Cada indicador responde al supervisor y devuelve filas
    con(4, 'CONSUMO_EXCESO', NULL, v_cod, v_n); res('K-01', 'CONSUMO_EXCESO devuelve filas (' || v_n || ')', v_cod = 0 AND v_n > 0, v_cod);
    con(4, 'ACUM_24H',       NULL, v_cod, v_n); res('K-02', 'ACUM_24H devuelve filas (' || v_n || ')',       v_cod = 0 AND v_n > 0, v_cod);
    con(4, 'CONCENTRACION',  NULL, v_cod, v_n); res('K-03', 'CONCENTRACION devuelve filas (' || v_n || ')',  v_cod = 0 AND v_n > 0, v_cod);
    con(4, 'BALANCE',        NULL, v_cod, v_n); res('K-04', 'BALANCE devuelve filas (' || v_n || ')',        v_cod = 0 AND v_n > 0, v_cod);
    con(4, 'AUTONOMIA',      NULL, v_cod, v_n); res('K-05', 'AUTONOMIA devuelve filas (' || v_n || ')',      v_cod = 0 AND v_n > 0, v_cod);
    con(4, 'VENTAS_PERIODO', NULL, v_cod, v_n); res('K-06', 'VENTAS_PERIODO devuelve filas (' || v_n || ')', v_cod = 0 AND v_n > 0, v_cod);
    con(4, 'ALERTAS',        NULL, v_cod, v_n); res('K-07', 'ALERTAS devuelve filas (' || v_n || ')',        v_cod = 0 AND v_n > 0, v_cod);
    con(4, 'TEMPORAL',       NULL, v_cod, v_n); res('K-08', 'TEMPORAL devuelve filas (' || v_n || ')',       v_cod = 0 AND v_n > 0, v_cod);
    con(4, 'CRUZADO',        NULL, v_cod, v_n); res('K-09', 'CRUZADO devuelve filas (' || v_n || ')',        v_cod = 0 AND v_n > 0, v_cod);
    con(4, 'balance', '{}', v_cod, v_n);        res('K-10', 'el nombre del indicador no distingue mayusculas y acepta {}', v_cod = 0 AND v_n > 0, v_cod);
    -- Filtros
    con(4, 'BALANCE', '{"id_estacion":1}', v_cod, v_n2);
    con(4, 'BALANCE', NULL, v_cod, v_n);
    res('F-01', 'filtro id_estacion=1 reduce BALANCE (' || v_n2 || ' de ' || v_n || ')', v_n2 > 0 AND v_n2 < v_n);
    con(4, 'ALERTAS', '{"estado":"PENDIENTE"}', v_cod, v_n2);
    con(4, 'ALERTAS', NULL, v_cod, v_n);
    res('F-02', 'filtro estado=PENDIENTE reduce ALERTAS (' || v_n2 || ' de ' || v_n || ')', v_n2 > 0 AND v_n2 < v_n);
    con(4, 'ALERTAS', '{"desde":"2026-12-01","hasta":"2026-12-31"}', v_cod, v_n2);
    res('F-03', 'filtro de fechas reduce ALERTAS (' || v_n2 || ')', v_n2 > 0 AND v_n2 < v_n);
    con(4, 'CONSUMO_EXCESO', '{"min_pct":300}', v_cod, v_n2);
    con(4, 'CONSUMO_EXCESO', NULL, v_cod, v_n);
    res('F-04', 'min_pct=300 devuelve menos que el 150 por defecto (' || v_n2 || ' de ' || v_n || ')', v_n2 > 0 AND v_n2 < v_n);
    con(4, 'CRUZADO', '{"limite":10}', v_cod, v_n);
    res('F-05', 'limite=10 devuelve exactamente 10 filas', v_cod = 0 AND v_n = 10, v_n);
    -- Seguridad y errores
    con(2, 'BALANCE', NULL, v_cod, v_n);     res('S-01', 'cajero NO accede (-20101)', v_cod = -20101, v_cod);
    con(3, 'BALANCE', NULL, v_cod, v_n);     res('S-02', 'auditor NO accede (-20101)', v_cod = -20101, v_cod);
    con(1, 'BALANCE', NULL, v_cod, v_n);     res('S-03', 'admin NO accede (-20101)', v_cod = -20101, v_cod);
    con(99999, 'BALANCE', NULL, v_cod, v_n); res('S-04', 'usuario inexistente (-20100)', v_cod = -20100, v_cod);
    con(NULL, 'BALANCE', NULL, v_cod, v_n);  res('S-05', 'sin sesion (-20100)', v_cod = -20100, v_cod);
    con(4, 'XYZ', NULL, v_cod, v_n);         res('S-06', 'indicador desconocido (-20103)', v_cod = -20103, v_cod);
    con(4, 'BALANCE', '{mal json', v_cod, v_n); res('S-07', 'JSON invalido (-20112)', v_cod = -20112, v_cod);
    con(4, 'BALANCE', '{"desde":"15/12/2026"}', v_cod, v_n); res('S-08', 'fecha mal escrita (-20122)', v_cod = -20122, v_cod);
    DBMS_OUTPUT.PUT_LINE('=== RESUMEN: ' || v_ok || ' OK, ' || v_fail || ' FALLAS ===');
END;
/
