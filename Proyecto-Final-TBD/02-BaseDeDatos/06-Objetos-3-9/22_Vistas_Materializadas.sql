-- =====================================================================
-- 22_Vistas_Materializadas.sql   (Enunciado 3.9 - parte 3)
-- Conexion: Proyecto_Combustibles (COMB). COMB ya tiene el privilegio
-- CREATE MATERIALIZED VIEW (verificado en el bloque 0 del script 20).
-- Ejecutar BLOQUE POR BLOQUE.
--
-- Crea 2 vistas materializadas de resumen (se refrescan bajo demanda):
--   MV_CONSUMO_DIARIO_ESTACION  ventas por estacion, combustible y dia
--   MV_ALERTAS_MENSUALES        alertas por mes, tipo y estado
-- y el procedimiento PR_REFRESCAR_VISTAS_MAT para actualizarlas.
-- =====================================================================
SET SERVEROUTPUT ON

-- ---------------------------------------------------------------------
-- BLOQUE 1. MV_CONSUMO_DIARIO_ESTACION
-- ---------------------------------------------------------------------
CREATE MATERIALIZED VIEW mv_consumo_diario_estacion
    BUILD IMMEDIATE
    REFRESH COMPLETE ON DEMAND
AS
SELECT s.id_estacion,
       es.nombre                       AS estacion,
       d.id_combustible,
       c.tipo                          AS combustible,
       TRUNC(v.fecha_hora)             AS dia,
       COUNT(*)                        AS nro_ventas,
       ROUND(SUM(v.cantidad), 2)       AS litros,
       ROUND(SUM(v.monto_total), 2)    AS monto
  FROM venta v
  JOIN dispensador d        ON d.id_dispensador = v.id_dispensador
  JOIN surtidor s           ON s.id_surtidor    = d.id_surtidor
  JOIN estacion_servicio es ON es.id_estacion   = s.id_estacion
  JOIN combustible c        ON c.id_combustible = d.id_combustible
 GROUP BY s.id_estacion, es.nombre, d.id_combustible, c.tipo, TRUNC(v.fecha_hora);

SELECT COUNT(*) AS filas, ROUND(SUM(litros), 2) AS litros_mv FROM mv_consumo_diario_estacion;
SELECT ROUND(SUM(cantidad), 2) AS litros_tabla_venta FROM venta;
-- Los dos totales de litros deben ser IGUALES.

-- ---------------------------------------------------------------------
-- BLOQUE 2. MV_ALERTAS_MENSUALES
-- ---------------------------------------------------------------------
CREATE MATERIALIZED VIEW mv_alertas_mensuales
    BUILD IMMEDIATE
    REFRESH COMPLETE ON DEMAND
AS
SELECT TRUNC(a.fecha_hora, 'MM') AS mes,
       a.tipo_alerta,
       a.estado,
       COUNT(*)                  AS nro_alertas
  FROM alerta a
 GROUP BY TRUNC(a.fecha_hora, 'MM'), a.tipo_alerta, a.estado;

SELECT COUNT(*) AS filas, SUM(nro_alertas) AS alertas_mv FROM mv_alertas_mensuales;
SELECT COUNT(*) AS alertas_tabla FROM alerta;
-- Los dos totales de alertas deben ser IGUALES.

-- ---------------------------------------------------------------------
-- BLOQUE 3. Procedimiento de refresco + permisos de lectura
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE pr_refrescar_vistas_mat IS
BEGIN
    DBMS_MVIEW.REFRESH('MV_CONSUMO_DIARIO_ESTACION', 'C');
    DBMS_MVIEW.REFRESH('MV_ALERTAS_MENSUALES', 'C');
END pr_refrescar_vistas_mat;
/
SHOW ERRORS

GRANT SELECT ON mv_consumo_diario_estacion TO rol_analista, rol_auditor;
GRANT SELECT ON mv_alertas_mensuales       TO rol_analista, rol_auditor;

SELECT mview_name, refresh_method, refresh_mode, last_refresh_date, staleness
  FROM user_mviews ORDER BY mview_name;

-- ---------------------------------------------------------------------
-- BLOQUE 4. Prueba del refresco: genera un dato nuevo y refresca
-- (se ejecutara DESPUES de aplicar las alertas EXCESO_CONSUMO en el
--  script 23; por ahora solo se deja creado el procedimiento).
-- ---------------------------------------------------------------------
-- EXEC pr_refrescar_vistas_mat;
