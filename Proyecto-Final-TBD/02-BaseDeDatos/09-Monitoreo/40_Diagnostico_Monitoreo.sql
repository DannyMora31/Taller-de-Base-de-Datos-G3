-- =====================================================================
-- 40_Diagnostico_Monitoreo.sql   (SOLO LECTURA - no modifica nada)
-- Enunciado 3.11, parte B: saber que informacion de Oracle podemos leer
-- con las vistas dinamicas V$ (alternativa nativa aceptada).
-- Ejecutar con la conexion Admin_SYSTEM (SYSTEM en FREEPDB1), Ctrl+A y F5.
-- AVISO: escrito sin poder probarlo en Oracle. Si un bloque da error
--        (por ejemplo ORA-00942), el script sigue; copie todo y envielo.
-- =====================================================================
SET LINESIZE 220
SET PAGESIZE 100
SET FEEDBACK ON

COLUMN stat_name FORMAT A30
COLUMN sql_texto FORMAT A60
COLUMN event     FORMAT A45
COLUMN wait_class FORMAT A18

PROMPT === M1. Estado de la instancia ===
SELECT instance_name, status, database_status, startup_time FROM v$instance;

PROMPT === M2. Contenedor actual (debe ser FREEPDB1) ===
SELECT SYS_CONTEXT('USERENV','CON_NAME') AS contenedor FROM dual;

PROMPT === M3. Sesiones de usuarios por estado ===
SELECT status, COUNT(*) AS sesiones
FROM   v$session
WHERE  type = 'USER'
GROUP  BY status
ORDER  BY status;

PROMPT === M4. Limites de recursos (sesiones y procesos: actual / maximo) ===
SELECT resource_name, current_utilization AS actual,
       max_utilization AS maximo_alcanzado, limit_value AS limite
FROM   v$resource_limit
WHERE  resource_name IN ('sessions','processes');

PROMPT === M5. Uso de tablespaces (porcentaje usado) ===
SELECT tablespace_name,
       ROUND(used_percent, 2) AS porcentaje_usado
FROM   dba_tablespace_usage_metrics
ORDER  BY used_percent DESC;

PROMPT === M6. Lecturas y escrituras fisicas acumuladas desde el inicio ===
SELECT name, value
FROM   v$sysstat
WHERE  name IN ('physical reads','physical writes','user commits','execute count')
ORDER  BY name;

PROMPT === M7. Eventos de espera principales (sin los de reposo) ===
SELECT event, wait_class, total_waits,
       ROUND(time_waited_micro / 1000000, 2) AS segundos_espera
FROM   v$system_event
WHERE  wait_class <> 'Idle'
ORDER  BY time_waited_micro DESC
FETCH FIRST 8 ROWS ONLY;

PROMPT === M8. Consultas SQL con mayor tiempo total (top 5) ===
SELECT sql_id, executions AS ejecuciones,
       ROUND(elapsed_time / 1000000, 2) AS segundos_totales,
       buffer_gets AS lecturas_logicas,
       SUBSTR(REPLACE(sql_text, CHR(10), ' '), 1, 60) AS sql_texto
FROM   v$sqlstats
ORDER  BY elapsed_time DESC
FETCH FIRST 5 ROWS ONLY;

PROMPT === M9. Consultas con mayor carga de lecturas (top 5) ===
SELECT sql_id, executions AS ejecuciones,
       buffer_gets AS lecturas_logicas,
       disk_reads AS lecturas_disco,
       SUBSTR(REPLACE(sql_text, CHR(10), ' '), 1, 60) AS sql_texto
FROM   v$sqlstats
ORDER  BY buffer_gets DESC
FETCH FIRST 5 ROWS ONLY;

PROMPT === M10. Datos del sistema operativo que Oracle ve (CPU, memoria) ===
SELECT stat_name, value
FROM   v$osstat
WHERE  stat_name IN ('NUM_CPUS','LOAD','PHYSICAL_MEMORY_BYTES','FREE_MEMORY_BYTES');
