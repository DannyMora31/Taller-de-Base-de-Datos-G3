-- =====================================================================
-- 20_Vistas_Analisis.sql   (Enunciado 3.9 - parte 1: vistas)
-- Ejecutar con la conexion Proyecto_Combustibles (usuario COMB), F5.
-- Crea 5 vistas de analisis. No modifica datos.
-- Se ejecuta por BLOQUES: copie y ejecute un bloque, revise, y siga.
-- =====================================================================

-- ---------------------------------------------------------------------
-- BLOQUE 0. Diagnostico (solo lectura)
-- ---------------------------------------------------------------------
SET SERVEROUTPUT ON
SELECT privilege FROM user_sys_privs ORDER BY 1;
SELECT COUNT(*) AS mediciones_existencia_surtidor FROM existencia_surtidor;
SELECT COUNT(DISTINCT id_surtidor || '-' || id_combustible) AS pares_surtidor_combustible FROM existencia_surtidor;

-- ---------------------------------------------------------------------
-- BLOQUE 1. V_CONSUMO_VS_CUPO
-- Consumo REAL de cada persona en cada bloque de cupo, frente al cupo
-- ESPERADO (cupo asignado a su vehiculo de referencia: el de mayor tanque
-- de su propiedad, igual criterio que PKG_OPERACIONES.cupo_persona).
-- consumo_total = subvencionado + internacional.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_consumo_vs_cupo AS
WITH ref AS (
    SELECT r.ci_propietario AS ci,
           c.grupo,
           ve.id_tipo_vehiculo,
           r.id_tipo_servicio,
           ROW_NUMBER() OVER (PARTITION BY r.ci_propietario, c.grupo
                              ORDER BY r.capacidad_tanque DESC, r.placa_vehiculo) AS rn
      FROM ruat r
      JOIN vehiculo ve   ON ve.placa_vehiculo = r.placa_vehiculo
                        AND ve.ci = r.ci_propietario
                        AND ve.estado = 'ACTIVO'
      JOIN combustible c ON c.id_combustible = r.id_combustible
),
vta AS (
    SELECT v.ci_comprador AS ci,
           c.grupo,
           TRUNC(v.fecha_hora) AS dia,
           v.cantidad,
           v.tipo_precio
      FROM venta v
      JOIN dispensador d ON d.id_dispensador = v.id_dispensador
      JOIN combustible c ON c.id_combustible = d.id_combustible
),
cb AS (
    SELECT vt.ci, vt.grupo,
           rc.id_regla_cupo, rc.cantidad_maxima AS cupo, rc.periodo_dias,
           rc.fecha_inicio + FLOOR((vt.dia - rc.fecha_inicio) / rc.periodo_dias) * rc.periodo_dias AS bloque_desde,
           vt.cantidad, vt.tipo_precio
      FROM vta vt
      JOIN ref ON ref.ci = vt.ci AND ref.grupo = vt.grupo AND ref.rn = 1
      JOIN regla_cupo rc ON rc.id_tipo_vehiculo = ref.id_tipo_vehiculo
                        AND rc.id_tipo_servicio = ref.id_tipo_servicio
                        AND rc.grupo = vt.grupo
                        AND rc.fecha_inicio <= vt.dia
                        AND (rc.fecha_fin IS NULL OR rc.fecha_fin >= vt.dia)
)
SELECT ci,
       grupo,
       id_regla_cupo,
       bloque_desde,
       bloque_desde + periodo_dias - 1                                          AS bloque_hasta,
       cupo                                                                     AS cupo_esperado,
       ROUND(SUM(cantidad), 2)                                                  AS consumo_real_total,
       ROUND(SUM(CASE WHEN tipo_precio = 'SUBVENCIONADO' THEN cantidad ELSE 0 END), 2) AS consumo_subvencionado,
       ROUND(SUM(CASE WHEN tipo_precio = 'INTERNACIONAL' THEN cantidad ELSE 0 END), 2) AS consumo_internacional,
       ROUND(SUM(cantidad) - cupo, 2)                                           AS diferencia,
       ROUND(100 * SUM(cantidad) / NULLIF(cupo, 0), 1)                          AS pct_del_cupo
  FROM cb
 GROUP BY ci, grupo, id_regla_cupo, cupo, periodo_dias, bloque_desde;

-- Revision del bloque 1 (debe responder sin error):
SELECT COUNT(*) AS filas_persona_bloque,
       SUM(CASE WHEN diferencia > 0 THEN 1 ELSE 0 END) AS con_exceso_sobre_cupo,
       MAX(pct_del_cupo) AS max_pct_del_cupo
  FROM v_consumo_vs_cupo;

-- ---------------------------------------------------------------------
-- BLOQUE 2. V_CONSUMO_PROPIETARIO
-- Consumo acumulado por persona (nombre enmascarado, sin huella).
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_consumo_propietario AS
SELECT p.ci,
       SUBSTR(p.nombre, 1, 1) || '***' || ' ' || SUBSTR(p.apellido, 1, 1) || '***' AS persona_enmascarada,
       (SELECT COUNT(*) FROM vehiculo ve WHERE ve.ci = p.ci)                          AS nro_vehiculos,
       NVL(c.nro_ventas, 0)                                                           AS nro_ventas,
       NVL(c.litros_total, 0)                                                         AS litros_total,
       NVL(c.litros_liquido, 0)                                                       AS litros_liquido,
       NVL(c.litros_gas, 0)                                                           AS litros_gas,
       NVL(c.litros_subvencionado, 0)                                                 AS litros_subvencionado,
       NVL(c.litros_internacional, 0)                                                 AS litros_internacional,
       NVL(c.monto_total, 0)                                                          AS monto_total,
       c.primera_compra,
       c.ultima_compra
  FROM persona p
  LEFT JOIN (
        SELECT v.ci_comprador                                                   AS ci,
               COUNT(*)                                                         AS nro_ventas,
               ROUND(SUM(v.cantidad), 2)                                        AS litros_total,
               ROUND(SUM(CASE WHEN cb.grupo = 'LIQUIDO' THEN v.cantidad ELSE 0 END), 2) AS litros_liquido,
               ROUND(SUM(CASE WHEN cb.grupo = 'GAS'     THEN v.cantidad ELSE 0 END), 2) AS litros_gas,
               ROUND(SUM(CASE WHEN v.tipo_precio = 'SUBVENCIONADO' THEN v.cantidad ELSE 0 END), 2) AS litros_subvencionado,
               ROUND(SUM(CASE WHEN v.tipo_precio = 'INTERNACIONAL' THEN v.cantidad ELSE 0 END), 2) AS litros_internacional,
               ROUND(SUM(v.monto_total), 2)                                     AS monto_total,
               MIN(v.fecha_hora)                                                AS primera_compra,
               MAX(v.fecha_hora)                                                AS ultima_compra
          FROM venta v
          JOIN dispensador d  ON d.id_dispensador = v.id_dispensador
          JOIN combustible cb ON cb.id_combustible = d.id_combustible
         GROUP BY v.ci_comprador
       ) c ON c.ci = p.ci;

SELECT COUNT(*) AS personas, SUM(CASE WHEN nro_ventas > 0 THEN 1 ELSE 0 END) AS con_compras,
       ROUND(SUM(litros_total), 2) AS litros_total
  FROM v_consumo_propietario;

-- ---------------------------------------------------------------------
-- BLOQUE 3. V_BALANCE_ESTACION
-- Balance por estacion y combustible:
-- existencia inicial + despachos - ventas = existencia estimada.
-- (existencia inicial = primera medicion registrada de cada surtidor)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_balance_estacion AS
WITH pares AS (
    SELECT DISTINCT e.id_surtidor, e.id_combustible FROM existencia_surtidor e
),
base AS (
    SELECT s.id_estacion,
           pa.id_surtidor,
           pa.id_combustible,
           (SELECT e1.cantidad_disponible FROM existencia_surtidor e1
             WHERE e1.id_surtidor = pa.id_surtidor AND e1.id_combustible = pa.id_combustible
             ORDER BY e1.fecha_actualizacion FETCH FIRST 1 ROW ONLY)                    AS existencia_inicial,
           (SELECT NVL(SUM(dp.cantidad), 0) FROM despacho dp
             WHERE dp.id_surtidor = pa.id_surtidor AND dp.id_combustible = pa.id_combustible
               AND dp.estado = 'REGISTRADO')                                             AS despachado,
           (SELECT NVL(SUM(v.cantidad), 0) FROM venta v
              JOIN dispensador d ON d.id_dispensador = v.id_dispensador
             WHERE d.id_surtidor = pa.id_surtidor AND d.id_combustible = pa.id_combustible) AS vendido,
           PKG_OPERACIONES.existencia_estimada(pa.id_surtidor, pa.id_combustible, SYSTIMESTAMP) AS existencia_estimada
      FROM pares pa
      JOIN surtidor s ON s.id_surtidor = pa.id_surtidor
)
SELECT b.id_estacion,
       es.nombre                                   AS estacion,
       b.id_combustible,
       cb.tipo                                     AS combustible,
       ROUND(SUM(b.existencia_inicial), 2)         AS existencia_inicial,
       ROUND(SUM(b.despachado), 2)                 AS despachado,
       ROUND(SUM(b.vendido), 2)                    AS vendido,
       ROUND(SUM(b.existencia_estimada), 2)        AS existencia_estimada,
       ROUND(SUM(b.existencia_inicial) + SUM(b.despachado) - SUM(b.vendido) - SUM(b.existencia_estimada), 2) AS descuadre
  FROM base b
  JOIN estacion_servicio es ON es.id_estacion = b.id_estacion
  JOIN combustible cb       ON cb.id_combustible = b.id_combustible
 GROUP BY b.id_estacion, es.nombre, b.id_combustible, cb.tipo;

SELECT COUNT(*) AS filas, MIN(existencia_estimada) AS min_existencia, MAX(ABS(descuadre)) AS max_descuadre_abs
  FROM v_balance_estacion;

-- ---------------------------------------------------------------------
-- BLOQUE 4. V_DIFERENCIA_MEDICIONES y V_ESTACIONES_DIFERENCIAS
-- Compara, entre dos mediciones fisicas consecutivas de un surtidor:
--   esperado = medicion anterior + despachos - ventas (en el intervalo)
--   real     = medicion posterior
-- Una diferencia negativa sostenida indica combustible que salio sin venta.
-- OJO: hoy solo existe la medicion inicial por surtidor; la vista quedara
-- vacia hasta que se registren nuevas mediciones fisicas (ver script 23).
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_diferencia_mediciones AS
WITH m AS (
    SELECT e.id_surtidor, e.id_combustible,
           e.cantidad_disponible, e.fecha_actualizacion,
           LAG(e.cantidad_disponible) OVER (PARTITION BY e.id_surtidor, e.id_combustible ORDER BY e.fecha_actualizacion) AS cant_ant,
           LAG(e.fecha_actualizacion) OVER (PARTITION BY e.id_surtidor, e.id_combustible ORDER BY e.fecha_actualizacion) AS fecha_ant
      FROM existencia_surtidor e
),
x AS (
    SELECT s.id_estacion, m.id_surtidor, m.id_combustible, m.fecha_ant, m.fecha_actualizacion,
           m.cant_ant,
           (SELECT NVL(SUM(dp.cantidad), 0) FROM despacho dp
             WHERE dp.id_surtidor = m.id_surtidor AND dp.id_combustible = m.id_combustible
               AND dp.estado = 'REGISTRADO'
               AND dp.fecha_hora > m.fecha_ant AND dp.fecha_hora <= m.fecha_actualizacion) AS despachado,
           (SELECT NVL(SUM(v.cantidad), 0) FROM venta v
              JOIN dispensador d ON d.id_dispensador = v.id_dispensador
             WHERE d.id_surtidor = m.id_surtidor AND d.id_combustible = m.id_combustible
               AND v.fecha_hora > m.fecha_ant AND v.fecha_hora <= m.fecha_actualizacion) AS vendido,
           m.cantidad_disponible AS existencia_real
      FROM m JOIN surtidor s ON s.id_surtidor = m.id_surtidor
     WHERE m.fecha_ant IS NOT NULL
)
SELECT id_estacion, id_surtidor, id_combustible, fecha_ant AS desde, fecha_actualizacion AS hasta,
       cant_ant AS existencia_anterior, despachado, vendido,
       ROUND(cant_ant + despachado - vendido, 2)                AS existencia_esperada,
       existencia_real,
       ROUND(existencia_real - (cant_ant + despachado - vendido), 2) AS diferencia
  FROM x;

CREATE OR REPLACE VIEW v_estaciones_diferencias AS
SELECT d.id_estacion,
       es.nombre                                   AS estacion,
       d.id_combustible,
       cb.tipo                                     AS combustible,
       COUNT(*)                                    AS nro_mediciones,
       ROUND(SUM(d.existencia_esperada), 2)        AS volumen_esperado,
       ROUND(SUM(d.existencia_real), 2)            AS volumen_real,
       ROUND(SUM(d.diferencia), 2)                 AS diferencia_neta,
       ROUND(SUM(ABS(d.diferencia)), 2)            AS diferencia_absoluta,
       ROUND(100 * SUM(d.diferencia) / NULLIF(SUM(d.existencia_esperada), 0), 2) AS pct_diferencia
  FROM v_diferencia_mediciones d
  JOIN estacion_servicio es ON es.id_estacion = d.id_estacion
  JOIN combustible cb       ON cb.id_combustible = d.id_combustible
 GROUP BY d.id_estacion, es.nombre, d.id_combustible, cb.tipo
HAVING SUM(ABS(d.diferencia)) > GREATEST(20, 0.005 * SUM(d.existencia_esperada));

SELECT COUNT(*) AS mediciones_comparables FROM v_diferencia_mediciones;
SELECT COUNT(*) AS estaciones_con_diferencia FROM v_estaciones_diferencias;

-- ---------------------------------------------------------------------
-- BLOQUE 5. Permisos de lectura para los roles de analisis y auditoria
-- (el dueno COMB puede otorgar SELECT sobre sus propias vistas)
-- ---------------------------------------------------------------------
GRANT SELECT ON v_consumo_vs_cupo         TO rol_analista, rol_auditor;
GRANT SELECT ON v_consumo_propietario     TO rol_analista, rol_auditor;
GRANT SELECT ON v_balance_estacion        TO rol_analista, rol_auditor;
GRANT SELECT ON v_diferencia_mediciones   TO rol_analista, rol_auditor;
GRANT SELECT ON v_estaciones_diferencias  TO rol_analista, rol_auditor;

SELECT view_name FROM user_views
 WHERE view_name IN ('V_CONSUMO_VS_CUPO','V_CONSUMO_PROPIETARIO','V_BALANCE_ESTACION',
                     'V_DIFERENCIA_MEDICIONES','V_ESTACIONES_DIFERENCIAS')
 ORDER BY 1;
