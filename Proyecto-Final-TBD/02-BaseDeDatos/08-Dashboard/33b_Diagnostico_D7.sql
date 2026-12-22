-- ============================================================================
-- 33b_Diagnostico_D7.sql   (SOLO LECTURA - ejecutar como COMB)
-- Repite el bloque D7 del script 33 (tenia un error mio de sintaxis) y agrega
-- la estacion que no tiene coordenadas. Ctrl+A y F5. No se pudo ejecutar al generarlo.
-- ============================================================================
SET LINESIZE 200
SET PAGESIZE 100
SET FEEDBACK OFF

PROMPT === D7. Estaciones con ventas en los ultimos 14 dias de los datos y en los 14 previos ===
WITH fin AS (SELECT MAX(TRUNC(fecha_hora)) AS f FROM venta),
v AS (
    SELECT s.id_estacion,
           SUM(CASE WHEN vt.fecha_hora >= fin.f - 13 THEN vt.cantidad ELSE 0 END) AS ult_14,
           SUM(CASE WHEN vt.fecha_hora <  fin.f - 13 AND vt.fecha_hora >= fin.f - 27 THEN vt.cantidad ELSE 0 END) AS prev_14
      FROM venta vt
      JOIN dispensador d ON d.id_dispensador = vt.id_dispensador
      JOIN surtidor s    ON s.id_surtidor = d.id_surtidor
      CROSS JOIN fin
     GROUP BY s.id_estacion
)
SELECT fin.f AS fecha_fin_datos, COUNT(*) AS estaciones,
       SUM(CASE WHEN v.ult_14 > 0 THEN 1 ELSE 0 END) AS con_ventas_ult_14,
       SUM(CASE WHEN v.prev_14 > 0 THEN 1 ELSE 0 END) AS con_ventas_prev_14,
       SUM(CASE WHEN v.prev_14 > 0 AND v.ult_14 > 1.3 * v.prev_14 THEN 1 ELSE 0 END) AS con_aumento_mayor_30_pct
  FROM v CROSS JOIN fin
 GROUP BY fin.f;

PROMPT === D12. Estacion(es) sin coordenadas ===
SELECT id_estacion, nombre, ciudad, departamento, estado
  FROM estacion_servicio WHERE latitud IS NULL OR longitud IS NULL;

PROMPT === FIN ===
