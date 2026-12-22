-- =====================================================================
-- 23_Pruebas_3_9.sql   (Enunciado 3.9 - pruebas)
-- ORDEN PREVIO: scripts 20, 20c, 21 y 22 ya ejecutados.
-- Ejecutar BLOQUE POR BLOQUE con F5. Cada bloque indica su CONEXION.
-- =====================================================================

-- #####################################################################
-- PARTE A  -  Conexion: Proyecto_Combustibles (COMB)
-- #####################################################################
SET SERVEROUTPUT ON

-- ---------------------------------------------------------------------
-- BLOQUE A1. Estado previo (solo lectura)
-- ---------------------------------------------------------------------
SELECT COUNT(*) AS alertas_total,
       SUM(CASE WHEN tipo_alerta = 'EXCESO_CONSUMO' THEN 1 ELSE 0 END) AS exceso_consumo
  FROM alerta;
-- Esperado antes de aplicar: 9456 y 0.

-- ---------------------------------------------------------------------
-- BLOQUE A2. Generar alertas EXCESO_CONSUMO con factor 5 (excesos graves)
-- Cambie el 5 por 3 si el grupo decide un umbral mas bajo (2301 alertas).
-- ---------------------------------------------------------------------
DECLARE
    v_n NUMBER;
BEGIN
    pkg_analisis.pr_alertas_exceso_consumo(DATE '2026-06-02', DATE '2026-12-14', 5, 1, v_n);
    DBMS_OUTPUT.PUT_LINE('Alertas generadas: ' || v_n);
END;
/

-- Segunda ejecucion: debe generar 0 (idempotente)
DECLARE
    v_n NUMBER;
BEGIN
    pkg_analisis.pr_alertas_exceso_consumo(DATE '2026-06-02', DATE '2026-12-14', 5, 1, v_n);
    DBMS_OUTPUT.PUT_LINE('Segunda ejecucion, alertas generadas: ' || v_n);
END;
/

SELECT COUNT(*) AS alertas_total,
       SUM(CASE WHEN tipo_alerta = 'EXCESO_CONSUMO' THEN 1 ELSE 0 END) AS exceso_consumo
  FROM alerta;
-- Esperado: 9456 + 473 = 9929 y 473.

-- ---------------------------------------------------------------------
-- BLOQUE A3. Refrescar las vistas materializadas y comparar con la tabla
-- ---------------------------------------------------------------------
EXEC pr_refrescar_vistas_mat;

SELECT (SELECT SUM(nro_alertas) FROM mv_alertas_mensuales) AS alertas_en_mv,
       (SELECT COUNT(*) FROM alerta)                       AS alertas_en_tabla,
       (SELECT ROUND(SUM(litros), 2) FROM mv_consumo_diario_estacion) AS litros_en_mv,
       (SELECT ROUND(SUM(cantidad), 2) FROM venta)                    AS litros_en_tabla
  FROM dual;
-- Los pares deben coincidir.

SELECT mview_name, TO_CHAR(last_refresh_date, 'YYYY-MM-DD HH24:MI:SS') AS ultimo_refresco, staleness
  FROM user_mviews ORDER BY mview_name;

-- ---------------------------------------------------------------------
-- BLOQUE A4. Funciones: consumo acumulado y diferencia volumetrica
-- ---------------------------------------------------------------------
-- (1) La funcion debe coincidir con la vista (319.46 L para ese bloque)
SELECT pkg_analisis.fn_consumo_acumulado('2000986', DATE '2026-12-01', DATE '2026-12-07', 'LIQUIDO')    AS consumo_total,
       pkg_analisis.fn_consumo_acumulado('2000986', DATE '2026-12-01', DATE '2026-12-07', 'LIQUIDO', 1) AS solo_subvencionado
  FROM dual;
SELECT consumo_real_total, consumo_subvencionado
  FROM v_consumo_vs_cupo
 WHERE ci = '2000986' AND bloque_desde = DATE '2026-12-01';

-- (2) Diferencia volumetrica: -913.76 (estacion 5), -596.23 (estacion 3), 0 (estacion 1)
SELECT pkg_analisis.fn_diferencia_estacion(5) AS est5,
       pkg_analisis.fn_diferencia_estacion(3) AS est3,
       pkg_analisis.fn_diferencia_estacion(1) AS est1
  FROM dual;

-- (3) Errores esperados (-20300, -20301, -20302)
BEGIN
    DBMS_OUTPUT.PUT_LINE('Prueba rango invalido: ' || pkg_analisis.fn_consumo_acumulado('2000986', DATE '2026-12-07', DATE '2026-12-01'));
EXCEPTION WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('Error esperado -> ' || SQLERRM);
END;
/
DECLARE v_n NUMBER;
BEGIN
    pkg_analisis.pr_alertas_exceso_consumo(DATE '2026-12-14', DATE '2026-06-02', 5, 0, v_n);
EXCEPTION WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('Error esperado -> ' || SQLERRM);
END;
/
DECLARE v_n NUMBER;
BEGIN
    pkg_analisis.pr_alertas_exceso_consumo(DATE '2026-06-02', DATE '2026-12-14', 0.5, 0, v_n);
EXCEPTION WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('Error esperado -> ' || SQLERRM);
END;
/

-- ---------------------------------------------------------------------
-- BLOQUE A5. Procedimientos de reporte (cursores de salida)
-- ---------------------------------------------------------------------
VARIABLE rc REFCURSOR

EXEC pkg_analisis.pr_reporte_alertas(DATE '2026-06-02', DATE '2026-12-14', :rc)
PRINT rc

EXEC pkg_analisis.pr_consumo_esperado_vs_real('2000986', DATE '2026-11-01', DATE '2026-12-14', :rc)
PRINT rc

EXEC pkg_analisis.pr_reporte_estacion(5, DATE '2026-12-08', DATE '2026-12-14', :rc)
PRINT rc

EXEC pkg_analisis.pr_reporte_balance(:rc)
PRINT rc

-- #####################################################################
-- PARTE B  -  Conexion: USR_ANALISTA
-- (Cada linea: lo que debe ocurrir esta indicado en el comentario)
-- #####################################################################
-- B1. Puede leer las vistas y las vistas materializadas  -> filas
SELECT COUNT(*) FROM comb.v_consumo_vs_cupo;
SELECT COUNT(*) FROM comb.v_estaciones_diferencias;
SELECT COUNT(*) FROM comb.mv_consumo_diario_estacion;

-- B2. NO puede leer tablas base -> ORA-00942
SELECT COUNT(*) FROM comb.venta;

-- B3. Puede ejecutar reportes y la simulacion (p_aplicar = 0)
SET SERVEROUTPUT ON
VARIABLE n NUMBER
EXEC comb.pkg_analisis.pr_alertas_exceso_consumo(DATE '2026-06-02', DATE '2026-12-14', 5, 0, :n)
PRINT n

-- B4. NO puede generar alertas (p_aplicar = 1) -> ORA-20303
EXEC comb.pkg_analisis.pr_alertas_exceso_consumo(DATE '2026-06-02', DATE '2026-12-14', 5, 1, :n)

-- #####################################################################
-- PARTE C  -  Conexion: USR_AUDITOR
-- #####################################################################
-- C1. Puede leer las vistas -> filas
SELECT COUNT(*) FROM comb.v_balance_estacion;
SELECT COUNT(*) FROM comb.mv_alertas_mensuales;

-- C2. NO puede generar alertas -> ORA-20303
VARIABLE n NUMBER
EXEC comb.pkg_analisis.pr_alertas_exceso_consumo(DATE '2026-06-02', DATE '2026-12-14', 5, 1, :n)
