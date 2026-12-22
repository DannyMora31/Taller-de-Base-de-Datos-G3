-- ============================================================================
-- 34_Vistas_Dashboard.sql   (ejecutar como COMB, Ctrl+A y F5)
-- Crea las vistas del dashboard gerencial (enunciado 3.8). SOLO crea vistas:
-- no modifica ni borra datos. Se puede ejecutar varias veces (CREATE OR REPLACE).
-- Requiere que existan v_consumo_vs_cupo, v_consumo_propietario y v_balance_estacion
-- (script 20). NO se pudo ejecutar al generarlo: anotar el resultado real.
--
-- Indicadores (3 por integrante):
--  Bloque 1 Fiscalizacion del consumo: 1 V_DASH_CONSUMO_EXCESO | 2 V_DASH_ACUM_24H | 3 V_DASH_CONCENTRACION
--  Bloque 2 Estaciones y control volumetrico: 4 V_DASH_BALANCE | 5 V_DASH_AUTONOMIA | 6 V_DASH_VENTAS_PERIODO
--  Bloque 3 Alertas y comportamiento: 7 V_DASH_ALERTAS | 8 V_DASH_TEMPORAL | 9 V_DASH_CRUZADO
-- Criterios: GNV se excluye de balance/autonomia/periodo (se mide en m3, no en litros).
-- La fecha de referencia de "ultimos N dias" es la ULTIMA venta registrada, no la fecha de hoy.
-- ============================================================================
SET SERVEROUTPUT ON
SET FEEDBACK ON

-- 1. Personas con consumo real frente al cupo esperado (por bloque de cupo)
CREATE OR REPLACE VIEW v_dash_consumo_exceso AS
SELECT c.ci,
       SUBSTR(p.nombre, 1, 1) || '*** ' || SUBSTR(p.apellido, 1, 1) || '***' AS persona,
       c.grupo, c.bloque_desde, c.bloque_hasta,
       c.cupo_esperado, c.consumo_real_total, c.diferencia, c.pct_del_cupo
  FROM v_consumo_vs_cupo c
  JOIN persona p ON p.ci = c.ci;

-- 2. Vehiculos con mas del doble de su tanque acumulado en 24 horas (una fila por venta que lo provoca)
CREATE OR REPLACE VIEW v_dash_acum_24h AS
WITH w AS (
    SELECT v.placa_vehiculo, v.ci_comprador, v.fecha_hora, s.id_estacion, r.capacidad_tanque,
           SUM(v.cantidad) OVER (PARTITION BY v.placa_vehiculo ORDER BY v.fecha_hora
                                 RANGE BETWEEN INTERVAL '1' DAY PRECEDING AND CURRENT ROW) AS acum_24h
      FROM venta v
      JOIN ruat r        ON r.placa_vehiculo = v.placa_vehiculo
      JOIN dispensador d ON d.id_dispensador = v.id_dispensador
      JOIN surtidor s    ON s.id_surtidor = d.id_surtidor
     WHERE v.placa_vehiculo IS NOT NULL AND r.capacidad_tanque > 0
)
SELECT w.placa_vehiculo, w.ci_comprador AS ci, w.fecha_hora,
       w.id_estacion, es.nombre AS estacion, es.departamento,
       ve.id_tipo_vehiculo, tv.nombre AS categoria,
       w.capacidad_tanque,
       ROUND(w.acum_24h, 2) AS acum_24h,
       ROUND(w.acum_24h / w.capacidad_tanque, 2) AS veces_tanque
  FROM w
  JOIN estacion_servicio es ON es.id_estacion = w.id_estacion
  JOIN vehiculo ve          ON ve.placa_vehiculo = w.placa_vehiculo
  JOIN tipo_vehiculo tv     ON tv.id_tipo_vehiculo = ve.id_tipo_vehiculo
 WHERE w.acum_24h > 2 * w.capacidad_tanque;

-- 3. Concentracion de compras: compradores que cargan en 2 o mas vehiculos distintos en un mes
CREATE OR REPLACE VIEW v_dash_concentracion AS
SELECT TRUNC(v.fecha_hora, 'MM') AS mes,
       v.ci_comprador AS ci,
       SUBSTR(p.nombre, 1, 1) || '*** ' || SUBSTR(p.apellido, 1, 1) || '***' AS persona,
       COUNT(DISTINCT v.placa_vehiculo) AS vehiculos_usados,
       COUNT(*) AS nro_ventas,
       ROUND(SUM(v.cantidad), 2) AS litros
  FROM venta v
  JOIN persona p ON p.ci = v.ci_comprador
 WHERE v.placa_vehiculo IS NOT NULL
 GROUP BY TRUNC(v.fecha_hora, 'MM'), v.ci_comprador, p.nombre, p.apellido
HAVING COUNT(DISTINCT v.placa_vehiculo) >= 2;

-- 4. Balance de estacion (sin GNV): recibido, vendido y saldo estimado
CREATE OR REPLACE VIEW v_dash_balance AS
SELECT b.id_estacion, b.estacion, es.departamento, b.id_combustible, b.combustible,
       b.existencia_inicial, b.despachado, b.vendido, b.existencia_estimada, b.descuadre,
       ROUND(100 * b.descuadre / NULLIF(b.existencia_inicial + b.despachado, 0), 2) AS descuadre_pct
  FROM v_balance_estacion b
  JOIN combustible c        ON c.id_combustible = b.id_combustible
  JOIN estacion_servicio es ON es.id_estacion = b.id_estacion
 WHERE c.familia <> 'GNV';

-- 5. Autonomia estimada (dias) = existencia estimada / ritmo diario de los ultimos 30 dias de datos
CREATE OR REPLACE VIEW v_dash_autonomia AS
WITH fin AS (SELECT MAX(TRUNC(fecha_hora)) AS f FROM venta),
rit AS (
    SELECT s.id_estacion, d.id_combustible, SUM(v.cantidad) AS litros_30d
      FROM venta v
      JOIN dispensador d ON d.id_dispensador = v.id_dispensador
      JOIN surtidor s    ON s.id_surtidor = d.id_surtidor
      CROSS JOIN fin
     WHERE v.fecha_hora >= fin.f - 29 AND v.fecha_hora < fin.f + 1
     GROUP BY s.id_estacion, d.id_combustible
)
SELECT b.id_estacion, b.estacion, b.departamento, b.id_combustible, b.combustible,
       b.existencia_estimada,
       NVL(r.litros_30d, 0) AS litros_30d,
       ROUND(NVL(r.litros_30d, 0) / 30, 2) AS ritmo_diario,
       CASE WHEN NVL(r.litros_30d, 0) = 0 THEN NULL
            ELSE ROUND(b.existencia_estimada / (r.litros_30d / 30), 1) END AS dias_autonomia,
       CASE WHEN NVL(r.litros_30d, 0) = 0 THEN 'SIN_VENTAS'
            WHEN b.existencia_estimada / (r.litros_30d / 30) < 3 THEN 'CRITICO'
            WHEN b.existencia_estimada / (r.litros_30d / 30) < 7 THEN 'ALERTA'
            ELSE 'NORMAL' END AS nivel
  FROM v_dash_balance b
  LEFT JOIN rit r ON r.id_estacion = b.id_estacion AND r.id_combustible = b.id_combustible;

-- 6. Ventas de los ultimos 14 dias frente a los 14 previos, por estacion (sin GNV)
CREATE OR REPLACE VIEW v_dash_ventas_periodo AS
WITH fin AS (SELECT MAX(TRUNC(fecha_hora)) AS f FROM venta),
v AS (
    SELECT s.id_estacion,
           SUM(CASE WHEN vt.fecha_hora >= fin.f - 13 THEN vt.cantidad ELSE 0 END) AS ult_14,
           SUM(CASE WHEN vt.fecha_hora <  fin.f - 13 AND vt.fecha_hora >= fin.f - 27 THEN vt.cantidad ELSE 0 END) AS prev_14
      FROM venta vt
      JOIN dispensador d ON d.id_dispensador = vt.id_dispensador
      JOIN combustible c ON c.id_combustible = d.id_combustible
      JOIN surtidor s    ON s.id_surtidor = d.id_surtidor
      CROSS JOIN fin
     WHERE c.familia <> 'GNV'
     GROUP BY s.id_estacion
)
SELECT es.id_estacion, es.nombre AS estacion, es.departamento,
       (SELECT f FROM fin) AS fecha_corte,
       ROUND(v.ult_14, 2) AS ult_14, ROUND(v.prev_14, 2) AS prev_14,
       ROUND(100 * (v.ult_14 - v.prev_14) / NULLIF(v.prev_14, 0), 1) AS variacion_pct,
       CASE WHEN v.prev_14 > 0 AND v.ult_14 > 1.3 * v.prev_14 THEN 'INUSUAL'
            WHEN v.prev_14 > 0 AND v.ult_14 < 0.7 * v.prev_14 THEN 'CAIDA'
            ELSE 'NORMAL' END AS nivel
  FROM v
  JOIN estacion_servicio es ON es.id_estacion = v.id_estacion;

-- 7. Gestion de alertas: estado, estacion (si la alerta nace de una venta) y reincidencia
CREATE OR REPLACE VIEW v_dash_alertas AS
SELECT a.id_alerta, a.tipo_alerta, a.estado, a.fecha_hora, a.ci, a.placa_vehiculo,
       s.id_estacion, es.nombre AS estacion,
       CASE WHEN a.ci IS NOT NULL THEN COUNT(*) OVER (PARTITION BY a.ci) END AS alertas_de_la_persona,
       CASE WHEN a.placa_vehiculo IS NOT NULL THEN COUNT(*) OVER (PARTITION BY a.placa_vehiculo) END AS alertas_de_la_placa
  FROM alerta a
  LEFT JOIN venta v             ON v.id_venta = a.id_venta
  LEFT JOIN dispensador d       ON d.id_dispensador = v.id_dispensador
  LEFT JOIN surtidor s          ON s.id_surtidor = d.id_surtidor
  LEFT JOIN estacion_servicio es ON es.id_estacion = s.id_estacion;

-- 8. Comportamiento temporal: alertas por dia, dia de la semana (1=lunes) y hora.
--    Se excluye EXCESO_CONSUMO: se genera por lote y su hora es la de ejecucion, no la de la operacion.
CREATE OR REPLACE VIEW v_dash_temporal AS
SELECT TRUNC(fecha_hora) AS dia,
       TRUNC(fecha_hora) - TRUNC(fecha_hora, 'IW') + 1 AS dia_semana,
       TO_NUMBER(TO_CHAR(fecha_hora, 'HH24')) AS hora,
       tipo_alerta,
       COUNT(*) AS alertas
  FROM alerta
 WHERE tipo_alerta <> 'EXCESO_CONSUMO'
 GROUP BY TRUNC(fecha_hora), TRUNC(fecha_hora) - TRUNC(fecha_hora, 'IW') + 1,
          TO_NUMBER(TO_CHAR(fecha_hora, 'HH24')), tipo_alerta;

-- 9. Abastecimiento cruzado: compras consecutivas de la misma placa en estaciones distintas,
--    a mas de 30 km y con velocidad necesaria mayor a 120 km/h (distancia en linea recta, Haversine)
CREATE OR REPLACE VIEW v_dash_cruzado AS
WITH vt AS (
    SELECT v.placa_vehiculo, v.ci_comprador, v.fecha_hora, s.id_estacion, e.latitud, e.longitud,
           LAG(v.fecha_hora)  OVER (PARTITION BY v.placa_vehiculo ORDER BY v.fecha_hora) AS f_ant,
           LAG(s.id_estacion) OVER (PARTITION BY v.placa_vehiculo ORDER BY v.fecha_hora) AS est_ant,
           LAG(e.latitud)     OVER (PARTITION BY v.placa_vehiculo ORDER BY v.fecha_hora) AS lat_ant,
           LAG(e.longitud)    OVER (PARTITION BY v.placa_vehiculo ORDER BY v.fecha_hora) AS lon_ant
      FROM venta v
      JOIN dispensador d       ON d.id_dispensador = v.id_dispensador
      JOIN surtidor s          ON s.id_surtidor = d.id_surtidor
      JOIN estacion_servicio e ON e.id_estacion = s.id_estacion
     WHERE v.placa_vehiculo IS NOT NULL
),
dist AS (
    SELECT placa_vehiculo, ci_comprador, f_ant, fecha_hora, est_ant, id_estacion,
           (CAST(fecha_hora AS DATE) - CAST(f_ant AS DATE)) * 24 AS horas,
           6371 * 2 * ASIN(SQRT(POWER(SIN((latitud - lat_ant) * ACOS(-1) / 360), 2)
                  + COS(lat_ant * ACOS(-1) / 180) * COS(latitud * ACOS(-1) / 180)
                  * POWER(SIN((longitud - lon_ant) * ACOS(-1) / 360), 2))) AS km
      FROM vt
     WHERE est_ant IS NOT NULL AND est_ant <> id_estacion AND latitud IS NOT NULL AND lat_ant IS NOT NULL
)
SELECT di.placa_vehiculo, di.ci_comprador AS ci,
       tv.nombre AS categoria, ve.id_tipo_vehiculo,
       di.f_ant AS fecha_anterior, di.fecha_hora AS fecha_actual,
       di.est_ant AS id_estacion_anterior, ea.nombre AS estacion_anterior,
       di.id_estacion AS id_estacion_actual, ec.nombre AS estacion_actual,
       ROUND(di.km, 1) AS km, ROUND(di.horas, 2) AS horas,
       ROUND(di.km / di.horas, 0) AS velocidad_kmh
  FROM dist di
  JOIN estacion_servicio ea ON ea.id_estacion = di.est_ant
  JOIN estacion_servicio ec ON ec.id_estacion = di.id_estacion
  JOIN vehiculo ve          ON ve.placa_vehiculo = di.placa_vehiculo
  JOIN tipo_vehiculo tv     ON tv.id_tipo_vehiculo = ve.id_tipo_vehiculo
 WHERE di.horas > 0 AND di.km >= 30 AND di.km / di.horas > 120;

-- ---------------------------------------------------------------------------
-- VERIFICACION 1: ninguna vista debe quedar INVALID (9 filas, todas VALID)
-- ---------------------------------------------------------------------------
SELECT object_name, status FROM user_objects
 WHERE object_type = 'VIEW' AND object_name LIKE 'V\_DASH\_%' ESCAPE '\' ORDER BY object_name;

-- VERIFICACION 2: filas de cada vista (ninguna debe dar error; las 9 deben tener filas)
SELECT 'V_DASH_CONSUMO_EXCESO' AS vista, COUNT(*) AS filas FROM v_dash_consumo_exceso UNION ALL
SELECT 'V_DASH_ACUM_24H',      COUNT(*) FROM v_dash_acum_24h      UNION ALL
SELECT 'V_DASH_CONCENTRACION', COUNT(*) FROM v_dash_concentracion UNION ALL
SELECT 'V_DASH_BALANCE',       COUNT(*) FROM v_dash_balance       UNION ALL
SELECT 'V_DASH_AUTONOMIA',     COUNT(*) FROM v_dash_autonomia     UNION ALL
SELECT 'V_DASH_VENTAS_PERIODO',COUNT(*) FROM v_dash_ventas_periodo UNION ALL
SELECT 'V_DASH_ALERTAS',       COUNT(*) FROM v_dash_alertas       UNION ALL
SELECT 'V_DASH_TEMPORAL',      COUNT(*) FROM v_dash_temporal      UNION ALL
SELECT 'V_DASH_CRUZADO',       COUNT(*) FROM v_dash_cruzado;
