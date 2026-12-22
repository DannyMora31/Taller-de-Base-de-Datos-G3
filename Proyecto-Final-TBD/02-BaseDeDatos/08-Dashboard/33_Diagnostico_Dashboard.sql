-- ============================================================================
-- 33_Diagnostico_Dashboard.sql   (SOLO LECTURA - ejecutar como COMB)
-- Comprueba que los datos alcanzan para los 9 indicadores del dashboard gerencial.
-- No crea ni modifica nada. Ctrl+A y F5. Puede tardar 10 a 60 segundos.
-- Pegue la salida COMPLETA (es corta). No se pudo ejecutar al generarlo.
-- ============================================================================
SET LINESIZE 200
SET PAGESIZE 100
SET FEEDBACK OFF

PROMPT === D1. Estaciones con coordenadas (indicador 9: abastecimiento cruzado) ===
SELECT COUNT(*) AS estaciones, COUNT(latitud) AS con_latitud, COUNT(longitud) AS con_longitud,
       COUNT(DISTINCT departamento) AS departamentos
  FROM estacion_servicio;

PROMPT === D2. Rango de fechas de las ventas y ventas por mes (todos los indicadores) ===
SELECT TO_CHAR(fecha_hora, 'YYYY-MM') AS mes, COUNT(*) AS ventas, ROUND(SUM(cantidad)) AS litros
  FROM venta GROUP BY TO_CHAR(fecha_hora, 'YYYY-MM') ORDER BY 1;

PROMPT === D3. Indicador 1: personas con consumo mayor a 150% del cupo esperado ===
SELECT COUNT(*) AS filas_persona_bloque,
       SUM(CASE WHEN pct_del_cupo > 150 THEN 1 ELSE 0 END) AS mas_de_150_pct,
       COUNT(DISTINCT CASE WHEN pct_del_cupo > 150 THEN ci END) AS personas_distintas,
       MAX(pct_del_cupo) AS maximo_pct
  FROM v_consumo_vs_cupo;

PROMPT === D4. Indicador 2: vehiculos con mas del doble de su tanque acumulado en 24 horas ===
WITH w AS (
    SELECT v.placa_vehiculo, v.fecha_hora, r.capacidad_tanque,
           SUM(v.cantidad) OVER (PARTITION BY v.placa_vehiculo ORDER BY v.fecha_hora
                                 RANGE BETWEEN INTERVAL '1' DAY PRECEDING AND CURRENT ROW) AS acum_24h
      FROM venta v
      JOIN ruat r ON r.placa_vehiculo = v.placa_vehiculo
     WHERE v.placa_vehiculo IS NOT NULL AND r.capacidad_tanque > 0
)
SELECT COUNT(*) AS ventanas_en_exceso, COUNT(DISTINCT placa_vehiculo) AS vehiculos_distintos,
       MAX(ROUND(acum_24h / capacidad_tanque, 2)) AS maximo_veces_el_tanque
  FROM w WHERE acum_24h > 2 * capacidad_tanque;

PROMPT === D5. Indicador 3: propietarios con 2 o mas vehiculos ===
SELECT COUNT(*) AS propietarios_2_o_mas_vehiculos, MAX(nro_vehiculos) AS max_vehiculos,
       MAX(litros_total) AS max_litros
  FROM v_consumo_propietario WHERE nro_vehiculos >= 2;

PROMPT === D6. Indicador 4: balance por estacion (filas y descuadre maximo) ===
SELECT COUNT(*) AS filas, COUNT(DISTINCT id_estacion) AS estaciones, MAX(ABS(descuadre)) AS max_descuadre_abs
  FROM v_balance_estacion;

PROMPT === D7. Indicadores 5 y 6: estaciones con ventas en los ultimos 14 dias del rango y en los 14 previos ===
WITH fin AS (SELECT MAX(TRUNC(fecha_hora)) AS f FROM venta),
v AS (
    SELECT s.id_estacion,
           SUM(CASE WHEN v.fecha_hora >= fin.f - 13 THEN v.cantidad ELSE 0 END) AS ult_14,
           SUM(CASE WHEN v.fecha_hora <  fin.f - 13 AND v.fecha_hora >= fin.f - 27 THEN v.cantidad ELSE 0 END) AS prev_14
      FROM venta v
      JOIN dispensador d ON d.id_dispensador = v.id_dispensador
      JOIN surtidor s    ON s.id_surtidor = d.id_surtidor
      CROSS JOIN fin
     GROUP BY s.id_estacion
)
SELECT (SELECT f FROM fin) AS fecha_fin_datos, COUNT(*) AS estaciones,
       SUM(CASE WHEN ult_14 > 0 THEN 1 ELSE 0 END) AS con_ventas_ult_14,
       SUM(CASE WHEN prev_14 > 0 THEN 1 ELSE 0 END) AS con_ventas_prev_14,
       SUM(CASE WHEN prev_14 > 0 AND ult_14 > 1.3 * prev_14 THEN 1 ELSE 0 END) AS con_aumento_mayor_30_pct
  FROM v;

PROMPT === D8. Indicador 7: alertas por tipo y estado ===
SELECT tipo_alerta, estado, COUNT(*) AS alertas FROM alerta GROUP BY tipo_alerta, estado ORDER BY 1, 2;

PROMPT === D9. Indicador 7: reincidentes (3 o mas alertas por persona o por placa) ===
SELECT (SELECT COUNT(*) FROM (SELECT ci FROM alerta WHERE ci IS NOT NULL GROUP BY ci HAVING COUNT(*) >= 3)) AS personas_reincidentes,
       (SELECT COUNT(*) FROM (SELECT placa_vehiculo FROM alerta WHERE placa_vehiculo IS NOT NULL GROUP BY placa_vehiculo HAVING COUNT(*) >= 3)) AS placas_reincidentes
  FROM dual;

PROMPT === D10. Indicador 8: alertas por hora del dia (para el mapa de calor) ===
SELECT TO_CHAR(fecha_hora, 'HH24') AS hora, COUNT(*) AS alertas
  FROM alerta GROUP BY TO_CHAR(fecha_hora, 'HH24') ORDER BY 1;

PROMPT === D11. Indicador 9: pares de compras de una misma placa en estaciones distintas con velocidad imposible (mas de 120 km/h) ===
WITH vt AS (
    SELECT v.placa_vehiculo, v.fecha_hora, s.id_estacion, e.latitud, e.longitud,
           LAG(v.fecha_hora)  OVER (PARTITION BY v.placa_vehiculo ORDER BY v.fecha_hora) AS f_ant,
           LAG(s.id_estacion) OVER (PARTITION BY v.placa_vehiculo ORDER BY v.fecha_hora) AS est_ant,
           LAG(e.latitud)     OVER (PARTITION BY v.placa_vehiculo ORDER BY v.fecha_hora) AS lat_ant,
           LAG(e.longitud)    OVER (PARTITION BY v.placa_vehiculo ORDER BY v.fecha_hora) AS lon_ant
      FROM venta v
      JOIN dispensador d ON d.id_dispensador = v.id_dispensador
      JOIN surtidor s    ON s.id_surtidor = d.id_surtidor
      JOIN estacion_servicio e ON e.id_estacion = s.id_estacion
     WHERE v.placa_vehiculo IS NOT NULL
),
dist AS (
    SELECT placa_vehiculo,
           (CAST(fecha_hora AS DATE) - CAST(f_ant AS DATE)) * 24 AS horas,
           6371 * 2 * ASIN(SQRT(POWER(SIN((latitud - lat_ant) * ACOS(-1) / 360), 2)
                  + COS(lat_ant * ACOS(-1) / 180) * COS(latitud * ACOS(-1) / 180)
                  * POWER(SIN((longitud - lon_ant) * ACOS(-1) / 360), 2))) AS km
      FROM vt
     WHERE est_ant IS NOT NULL AND est_ant <> id_estacion AND latitud IS NOT NULL AND lat_ant IS NOT NULL
)
SELECT COUNT(*) AS pares_estaciones_distintas,
       SUM(CASE WHEN horas > 0 AND km / horas > 120 THEN 1 ELSE 0 END) AS pares_velocidad_imposible,
       COUNT(DISTINCT CASE WHEN horas > 0 AND km / horas > 120 THEN placa_vehiculo END) AS vehiculos_distintos
  FROM dist;

PROMPT === FIN DEL DIAGNOSTICO ===
