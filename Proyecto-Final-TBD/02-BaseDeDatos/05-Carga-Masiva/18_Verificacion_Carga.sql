-- ============================================================================
-- 18_Verificacion_Carga.sql   (ejecutar como COMB, despues de los 4 tramos de 17)
-- Solo lectura. Compara lo cargado con los minimos del enunciado.
-- ============================================================================
SET LINESIZE 200
SET PAGESIZE 100

PROMPT === 1. VOLUMENES vs MINIMOS DEL ENUNCIADO ===
SELECT 'Personas (usuarios finales)' concepto, COUNT(*) real, 1000 minimo FROM persona WHERE LENGTH(ci) = 7 AND ci LIKE '20%'
UNION ALL SELECT 'Vehiculos',  COUNT(*), 1500 FROM vehiculo
UNION ALL SELECT 'Estaciones', COUNT(*), 20   FROM estacion_servicio
UNION ALL SELECT 'Operaciones de abastecimiento (ventas)', COUNT(*), 50000 FROM venta
UNION ALL SELECT 'Dias de historial', TRUNC(CAST(MAX(fecha_hora) AS DATE) - CAST(MIN(fecha_hora) AS DATE)), 180 FROM venta;

PROMPT === 2. RANGO DE FECHAS ===
SELECT MIN(fecha_hora) primera_venta, MAX(fecha_hora) ultima_venta FROM venta;

PROMPT === 3. VENTAS POR MES Y TIPO DE PRECIO ===
SELECT TO_CHAR(fecha_hora, 'YYYY-MM') mes, tipo_precio, COUNT(*) filas, ROUND(SUM(cantidad)) litros
  FROM venta GROUP BY TO_CHAR(fecha_hora, 'YYYY-MM'), tipo_precio ORDER BY 1, 2;

PROMPT === 4. VENTAS POR COMBUSTIBLE ===
SELECT c.tipo, COUNT(*) ventas, ROUND(SUM(v.cantidad)) litros
  FROM venta v JOIN dispensador d ON d.id_dispensador = v.id_dispensador
  JOIN combustible c ON c.id_combustible = d.id_combustible GROUP BY c.tipo ORDER BY 2 DESC;

PROMPT === 5. ALERTAS POR TIPO (escenarios anomalos) ===
SELECT tipo_alerta, COUNT(*) alertas FROM alerta GROUP BY tipo_alerta ORDER BY 2 DESC;

PROMPT === 6. DESPACHOS ===
SELECT estado, COUNT(*) filas, ROUND(SUM(cantidad)) litros FROM despacho GROUP BY estado;
SELECT accion, COUNT(*) filas FROM auditoria_general GROUP BY accion ORDER BY 2 DESC;

PROMPT === 7. INTEGRIDAD (todos deben dar 0) ===
SELECT 'ventas sin usuario' control, COUNT(*) problemas FROM venta WHERE id_usuario IS NULL
UNION ALL SELECT 'ventas con cantidad <= 0', COUNT(*) FROM venta WHERE cantidad <= 0
UNION ALL SELECT 'ventas con monto negativo', COUNT(*) FROM venta WHERE monto_total < 0
UNION ALL SELECT 'despachos sin usuario', COUNT(*) FROM despacho WHERE id_usuario IS NULL
UNION ALL SELECT 'vehiculos sin RUAT', COUNT(*) FROM vehiculo v WHERE NOT EXISTS (SELECT 1 FROM ruat r WHERE r.placa_vehiculo = v.placa_vehiculo);

PROMPT === 8. EXISTENCIA ESTIMADA AL FINAL POR SURTIDOR LIQUIDO (no debe ser negativa ni superar 40.000) ===
SELECT MIN(e) minimo, ROUND(AVG(e)) promedio, MAX(e) maximo, SUM(CASE WHEN e < 0 THEN 1 ELSE 0 END) negativos
  FROM (SELECT PKG_OPERACIONES.existencia_estimada(d.id_surtidor, d.id_combustible, TIMESTAMP '2026-12-15 00:00:00') e
          FROM (SELECT DISTINCT d.id_surtidor, d.id_combustible
                  FROM dispensador d JOIN combustible c ON c.id_combustible = d.id_combustible
                  JOIN surtidor s ON s.id_surtidor = d.id_surtidor
                 WHERE c.grupo = 'LIQUIDO' AND s.capacidad_maxima IS NOT NULL) d);
