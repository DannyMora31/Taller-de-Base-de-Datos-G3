-- =====================================================================
-- 21_PKG_ANALISIS.sql   (Enunciado 3.9 - parte 2: funciones y procedimientos)
-- Conexion: Proyecto_Combustibles (COMB). Requiere las vistas del script 20.
-- Ejecutar BLOQUE POR BLOQUE (seleccione el bloque y F5).
--
-- Contenido del paquete PKG_ANALISIS:
--   fn_consumo_acumulado ........ litros comprados por una persona en un rango
--   pr_alertas_exceso_consumo ... genera alertas EXCESO_CONSUMO (con modo prueba)
--   fn_diferencia_estacion ...... diferencia volumetrica (real - esperado) de una estacion
--   pr_consumo_esperado_vs_real . reporte por persona: cupo esperado vs consumo real
--   pr_reporte_estacion ......... ventas por dia y combustible de una estacion
--   pr_reporte_alertas .......... alertas por tipo y estado en un rango
--   pr_reporte_balance .......... balance por estacion y combustible
-- =====================================================================
SET SERVEROUTPUT ON

-- ---------------------------------------------------------------------
-- BLOQUE 1. Especificacion del paquete
-- ---------------------------------------------------------------------
CREATE OR REPLACE PACKAGE pkg_analisis AS

    -- Litros comprados por p_ci entre p_desde y p_hasta (ambos dias incluidos).
    -- p_grupo: 'LIQUIDO' / 'GAS' o NULL para todos.
    -- p_solo_subv = 1 cuenta solo ventas a precio subvencionado.
    FUNCTION fn_consumo_acumulado (
        p_ci         IN VARCHAR2,
        p_desde      IN DATE,
        p_hasta      IN DATE,
        p_grupo      IN VARCHAR2 DEFAULT NULL,
        p_solo_subv  IN NUMBER   DEFAULT 0
    ) RETURN NUMBER;

    -- Genera una alerta EXCESO_CONSUMO por cada persona y bloque de cupo COMPLETO
    -- dentro de [p_desde, p_hasta] cuyo consumo total supere p_factor veces su cupo.
    -- p_aplicar = 0 (por defecto): solo cuenta y muestra ejemplos, NO inserta.
    -- p_aplicar = 1: inserta las alertas (solo el propietario del esquema).
    -- Es idempotente: no repite una alerta del mismo bloque.
    PROCEDURE pr_alertas_exceso_consumo (
        p_desde      IN  DATE,
        p_hasta      IN  DATE,
        p_factor     IN  NUMBER DEFAULT 3,
        p_aplicar    IN  NUMBER DEFAULT 0,
        p_generadas  OUT NUMBER
    );

    -- Suma de (existencia real - existencia esperada) de las mediciones fisicas
    -- cuya fecha cae en [p_desde, p_hasta]. Negativo = combustible faltante.
    -- p_id_combustible NULL = todos los combustibles.
    FUNCTION fn_diferencia_estacion (
        p_id_estacion    IN NUMBER,
        p_id_combustible IN NUMBER DEFAULT NULL,
        p_desde          IN DATE   DEFAULT DATE '2000-01-01',
        p_hasta          IN DATE   DEFAULT DATE '2999-12-31'
    ) RETURN NUMBER;

    PROCEDURE pr_consumo_esperado_vs_real (
        p_ci     IN  VARCHAR2,
        p_desde  IN  DATE,
        p_hasta  IN  DATE,
        p_rc     OUT SYS_REFCURSOR
    );

    PROCEDURE pr_reporte_estacion (
        p_id_estacion IN  NUMBER,
        p_desde       IN  DATE,
        p_hasta       IN  DATE,
        p_rc          OUT SYS_REFCURSOR
    );

    PROCEDURE pr_reporte_alertas (
        p_desde  IN  DATE,
        p_hasta  IN  DATE,
        p_rc     OUT SYS_REFCURSOR
    );

    PROCEDURE pr_reporte_balance (
        p_rc  OUT SYS_REFCURSOR
    );

END pkg_analisis;
/
SHOW ERRORS

-- ---------------------------------------------------------------------
-- BLOQUE 2. Cuerpo del paquete
-- ---------------------------------------------------------------------
CREATE OR REPLACE PACKAGE BODY pkg_analisis AS

    -- Alertas pendientes de crear (persona/bloque que supera p_f veces el cupo)
    CURSOR c_exceso (p_d DATE, p_h DATE, p_f NUMBER) IS
        SELECT v.ci,
               'Bloque ' || TO_CHAR(v.bloque_desde, 'YYYY-MM-DD') || ' a ' || TO_CHAR(v.bloque_hasta, 'YYYY-MM-DD')
                 || ' (' || v.grupo || '): consumo ' || TO_CHAR(v.consumo_real_total, 'FM999990.00')
                 || ' L = ' || TO_CHAR(v.pct_del_cupo, 'FM999990.0') || ' % del cupo de '
                 || TO_CHAR(v.cupo_esperado, 'FM999990.00') || ' L' AS descripcion,
               LEAST(CAST(v.bloque_hasta + 1 AS TIMESTAMP) - INTERVAL '1' SECOND, SYSTIMESTAMP) AS fecha_alerta,
               v.bloque_desde, v.bloque_hasta, v.grupo
          FROM v_consumo_vs_cupo v
         WHERE v.bloque_desde >= p_d
           AND v.bloque_hasta <= p_h
           AND v.consumo_real_total > v.cupo_esperado * p_f
           AND NOT EXISTS (
                 SELECT 1 FROM alerta a
                  WHERE a.ci = v.ci
                    AND a.tipo_alerta = 'EXCESO_CONSUMO'
                    AND a.descripcion LIKE 'Bloque ' || TO_CHAR(v.bloque_desde, 'YYYY-MM-DD')
                                           || ' a ' || TO_CHAR(v.bloque_hasta, 'YYYY-MM-DD')
                                           || ' (' || v.grupo || ')%')
         ORDER BY v.pct_del_cupo DESC;

    ----------------------------------------------------------------------
    FUNCTION fn_consumo_acumulado (
        p_ci         IN VARCHAR2,
        p_desde      IN DATE,
        p_hasta      IN DATE,
        p_grupo      IN VARCHAR2 DEFAULT NULL,
        p_solo_subv  IN NUMBER   DEFAULT 0
    ) RETURN NUMBER IS
        v_total NUMBER;
    BEGIN
        IF p_ci IS NULL OR p_desde IS NULL OR p_hasta IS NULL OR p_hasta < p_desde THEN
            RAISE_APPLICATION_ERROR(-20300, 'Parametros invalidos: CI y rango de fechas (desde <= hasta) son obligatorios.');
        END IF;
        SELECT NVL(SUM(v.cantidad), 0)
          INTO v_total
          FROM venta v
          JOIN dispensador d ON d.id_dispensador = v.id_dispensador
          JOIN combustible c ON c.id_combustible = d.id_combustible
         WHERE v.ci_comprador = p_ci
           AND (p_grupo IS NULL OR c.grupo = p_grupo)
           AND (NVL(p_solo_subv, 0) = 0 OR v.tipo_precio = 'SUBVENCIONADO')
           AND v.fecha_hora >= CAST(TRUNC(p_desde) AS TIMESTAMP)
           AND v.fecha_hora <  CAST(TRUNC(p_hasta) + 1 AS TIMESTAMP);
        RETURN ROUND(v_total, 2);
    END fn_consumo_acumulado;

    ----------------------------------------------------------------------
    PROCEDURE pr_alertas_exceso_consumo (
        p_desde      IN  DATE,
        p_hasta      IN  DATE,
        p_factor     IN  NUMBER DEFAULT 3,
        p_aplicar    IN  NUMBER DEFAULT 0,
        p_generadas  OUT NUMBER
    ) IS
        v_n NUMBER := 0;
    BEGIN
        p_generadas := 0;
        IF p_desde IS NULL OR p_hasta IS NULL OR p_hasta < p_desde THEN
            RAISE_APPLICATION_ERROR(-20301, 'Rango de fechas invalido (desde <= hasta).');
        END IF;
        IF p_factor IS NULL OR p_factor < 1 THEN
            RAISE_APPLICATION_ERROR(-20302, 'El factor debe ser mayor o igual a 1.');
        END IF;
        -- CURRENT_USER = duenio del paquete (derechos del definidor); SESSION_USER = quien llama.
        IF NVL(p_aplicar, 0) = 1
           AND SYS_CONTEXT('USERENV', 'SESSION_USER') <> SYS_CONTEXT('USERENV', 'CURRENT_USER') THEN
            RAISE_APPLICATION_ERROR(-20303, 'Solo el propietario del esquema puede generar alertas (p_aplicar = 1).');
        END IF;

        FOR r IN c_exceso(TRUNC(p_desde), TRUNC(p_hasta), p_factor) LOOP
            v_n := v_n + 1;
            IF NVL(p_aplicar, 0) = 1 THEN
                INSERT INTO alerta (ci, tipo_alerta, descripcion, fecha_hora, estado)
                VALUES (r.ci, 'EXCESO_CONSUMO', SUBSTR(r.descripcion, 1, 400), r.fecha_alerta, 'PENDIENTE');
            ELSIF v_n <= 5 THEN
                DBMS_OUTPUT.PUT_LINE('  ejemplo ' || v_n || ': CI ' || r.ci || ' - ' || r.descripcion);
            END IF;
        END LOOP;

        IF NVL(p_aplicar, 0) = 1 THEN
            COMMIT;
        END IF;
        p_generadas := v_n;
    END pr_alertas_exceso_consumo;

    ----------------------------------------------------------------------
    FUNCTION fn_diferencia_estacion (
        p_id_estacion    IN NUMBER,
        p_id_combustible IN NUMBER DEFAULT NULL,
        p_desde          IN DATE   DEFAULT DATE '2000-01-01',
        p_hasta          IN DATE   DEFAULT DATE '2999-12-31'
    ) RETURN NUMBER IS
        v_dif NUMBER;
    BEGIN
        SELECT NVL(SUM(d.diferencia), 0)
          INTO v_dif
          FROM v_diferencia_mediciones d
         WHERE d.id_estacion = p_id_estacion
           AND (p_id_combustible IS NULL OR d.id_combustible = p_id_combustible)
           AND d.hasta >= CAST(TRUNC(p_desde) AS TIMESTAMP)
           AND d.hasta <  CAST(TRUNC(p_hasta) + 1 AS TIMESTAMP);
        RETURN ROUND(v_dif, 2);
    END fn_diferencia_estacion;

    ----------------------------------------------------------------------
    PROCEDURE pr_consumo_esperado_vs_real (
        p_ci     IN  VARCHAR2,
        p_desde  IN  DATE,
        p_hasta  IN  DATE,
        p_rc     OUT SYS_REFCURSOR
    ) IS
    BEGIN
        IF p_ci IS NULL OR p_desde IS NULL OR p_hasta IS NULL OR p_hasta < p_desde THEN
            RAISE_APPLICATION_ERROR(-20300, 'Parametros invalidos: CI y rango de fechas (desde <= hasta) son obligatorios.');
        END IF;
        OPEN p_rc FOR
            SELECT v.bloque_desde, v.bloque_hasta, v.grupo,
                   v.cupo_esperado, v.consumo_subvencionado, v.consumo_internacional,
                   v.consumo_real_total, v.diferencia, v.pct_del_cupo
              FROM v_consumo_vs_cupo v
             WHERE v.ci = p_ci
               AND v.bloque_hasta >= TRUNC(p_desde)
               AND v.bloque_desde <= TRUNC(p_hasta)
             ORDER BY v.bloque_desde, v.grupo;
    END pr_consumo_esperado_vs_real;

    ----------------------------------------------------------------------
    PROCEDURE pr_reporte_estacion (
        p_id_estacion IN  NUMBER,
        p_desde       IN  DATE,
        p_hasta       IN  DATE,
        p_rc          OUT SYS_REFCURSOR
    ) IS
        v_n NUMBER;
    BEGIN
        IF p_desde IS NULL OR p_hasta IS NULL OR p_hasta < p_desde THEN
            RAISE_APPLICATION_ERROR(-20301, 'Rango de fechas invalido (desde <= hasta).');
        END IF;
        SELECT COUNT(*) INTO v_n FROM estacion_servicio WHERE id_estacion = p_id_estacion;
        IF v_n = 0 THEN
            RAISE_APPLICATION_ERROR(-20304, 'La estacion no existe.');
        END IF;
        OPEN p_rc FOR
            SELECT TRUNC(v.fecha_hora)        AS dia,
                   c.tipo                     AS combustible,
                   COUNT(*)                   AS nro_ventas,
                   ROUND(SUM(v.cantidad), 2)  AS litros,
                   ROUND(SUM(v.monto_total), 2) AS monto
              FROM venta v
              JOIN dispensador d ON d.id_dispensador = v.id_dispensador
              JOIN surtidor s    ON s.id_surtidor    = d.id_surtidor
              JOIN combustible c ON c.id_combustible = d.id_combustible
             WHERE s.id_estacion = p_id_estacion
               AND v.fecha_hora >= CAST(TRUNC(p_desde) AS TIMESTAMP)
               AND v.fecha_hora <  CAST(TRUNC(p_hasta) + 1 AS TIMESTAMP)
             GROUP BY TRUNC(v.fecha_hora), c.tipo
             ORDER BY 1, 2;
    END pr_reporte_estacion;

    ----------------------------------------------------------------------
    PROCEDURE pr_reporte_alertas (
        p_desde  IN  DATE,
        p_hasta  IN  DATE,
        p_rc     OUT SYS_REFCURSOR
    ) IS
    BEGIN
        IF p_desde IS NULL OR p_hasta IS NULL OR p_hasta < p_desde THEN
            RAISE_APPLICATION_ERROR(-20301, 'Rango de fechas invalido (desde <= hasta).');
        END IF;
        OPEN p_rc FOR
            SELECT a.tipo_alerta, a.estado, COUNT(*) AS nro_alertas
              FROM alerta a
             WHERE a.fecha_hora >= CAST(TRUNC(p_desde) AS TIMESTAMP)
               AND a.fecha_hora <  CAST(TRUNC(p_hasta) + 1 AS TIMESTAMP)
             GROUP BY a.tipo_alerta, a.estado
             ORDER BY nro_alertas DESC, a.tipo_alerta;
    END pr_reporte_alertas;

    ----------------------------------------------------------------------
    PROCEDURE pr_reporte_balance (
        p_rc  OUT SYS_REFCURSOR
    ) IS
    BEGIN
        OPEN p_rc FOR
            SELECT b.id_estacion, b.estacion, b.combustible,
                   b.existencia_inicial, b.despachado, b.vendido,
                   b.existencia_estimada, b.descuadre
              FROM v_balance_estacion b
             ORDER BY b.id_estacion, b.combustible;
    END pr_reporte_balance;

END pkg_analisis;
/
SHOW ERRORS

SELECT object_name, object_type, status FROM user_objects
 WHERE object_name = 'PKG_ANALISIS' ORDER BY object_type;
-- Esperado: PACKAGE y PACKAGE BODY, ambos VALID.

-- ---------------------------------------------------------------------
-- BLOQUE 3. Permisos de ejecucion
-- (solo lectura/reportes para analista y auditor; la generacion de alertas
--  esta restringida dentro del propio procedimiento)
-- ---------------------------------------------------------------------
GRANT EXECUTE ON pkg_analisis TO rol_analista, rol_auditor;

-- ---------------------------------------------------------------------
-- BLOQUE 4. Prueba en modo simulacion (NO inserta nada)
-- Cuenta cuantas alertas EXCESO_CONSUMO se generarian con factor 3 y 5.
-- ---------------------------------------------------------------------
DECLARE
    v_n3 NUMBER;
    v_n5 NUMBER;
BEGIN
    DBMS_OUTPUT.PUT_LINE('Factor 3 (simulacion):');
    pkg_analisis.pr_alertas_exceso_consumo(DATE '2026-06-02', DATE '2026-12-14', 3, 0, v_n3);
    DBMS_OUTPUT.PUT_LINE('  alertas que se generarian: ' || v_n3);
    pkg_analisis.pr_alertas_exceso_consumo(DATE '2026-06-02', DATE '2026-12-14', 5, 0, v_n5);
    DBMS_OUTPUT.PUT_LINE('Factor 5: alertas que se generarian: ' || v_n5);
END;
/
