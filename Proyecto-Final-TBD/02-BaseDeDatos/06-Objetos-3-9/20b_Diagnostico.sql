-- =====================================================================
-- 20b_Diagnostico.sql  (SOLO LECTURA)  - conexion Proyecto_Combustibles
-- Seleccione TODO el archivo y ejecute con F5. Pegue toda la salida.
-- =====================================================================
SET SERVEROUTPUT ON
SET LINESIZE 200
SET PAGESIZE 100

PROMPT === A. Las mediciones comparables (segunda medicion de un surtidor) ===
SELECT d.id_estacion, d.id_surtidor, d.id_combustible,
       TO_CHAR(d.desde,'YYYY-MM-DD HH24:MI') AS desde,
       TO_CHAR(d.hasta,'YYYY-MM-DD HH24:MI') AS hasta,
       d.existencia_anterior, d.despachado, d.vendido,
       d.existencia_esperada, d.existencia_real, d.diferencia
  FROM v_diferencia_mediciones d
 ORDER BY d.id_estacion, d.id_surtidor;

PROMPT === B. Filas del balance que no cuadran ===
SELECT id_estacion, combustible, existencia_inicial, despachado, vendido,
       existencia_estimada, descuadre
  FROM v_balance_estacion
 WHERE ABS(descuadre) > 0.01
 ORDER BY ABS(descuadre) DESC;

PROMPT === C. Cupo: bloques por grupo y exceso ===
SELECT grupo,
       COUNT(*)                                             AS bloques,
       SUM(CASE WHEN diferencia > 0 THEN 1 ELSE 0 END)      AS exceden_total,
       SUM(CASE WHEN consumo_subvencionado > cupo_esperado + 0.005 THEN 1 ELSE 0 END) AS exceden_subvencionado,
       MIN(cupo_esperado) AS cupo_min, MAX(cupo_esperado) AS cupo_max,
       ROUND(AVG(consumo_real_total), 1) AS consumo_prom
  FROM v_consumo_vs_cupo
 GROUP BY grupo;

PROMPT === D. Distribucion del consumo total como % del cupo ===
SELECT CASE WHEN pct_del_cupo <= 100 THEN '1) hasta 100%'
            WHEN pct_del_cupo <= 150 THEN '2) 100-150%'
            WHEN pct_del_cupo <= 200 THEN '3) 150-200%'
            WHEN pct_del_cupo <= 300 THEN '4) 200-300%'
            WHEN pct_del_cupo <= 500 THEN '5) 300-500%'
            ELSE '6) mas de 500%' END AS tramo,
       COUNT(*) AS bloques
  FROM v_consumo_vs_cupo
 GROUP BY CASE WHEN pct_del_cupo <= 100 THEN '1) hasta 100%'
            WHEN pct_del_cupo <= 150 THEN '2) 100-150%'
            WHEN pct_del_cupo <= 200 THEN '3) 150-200%'
            WHEN pct_del_cupo <= 300 THEN '4) 200-300%'
            WHEN pct_del_cupo <= 500 THEN '5) 300-500%'
            ELSE '6) mas de 500%' END
 ORDER BY 1;

PROMPT === E. Cupos vigentes (para entender las escalas) ===
SELECT rc.grupo, tv.nombre AS tipo_vehiculo, rc.periodo_dias, rc.cantidad_maxima
  FROM regla_cupo rc JOIN tipo_vehiculo tv ON tv.id_tipo_vehiculo = rc.id_tipo_vehiculo
 ORDER BY rc.grupo, tv.nombre;
