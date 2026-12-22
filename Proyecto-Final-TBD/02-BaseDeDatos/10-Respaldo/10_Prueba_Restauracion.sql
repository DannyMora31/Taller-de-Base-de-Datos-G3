-- ============================================================================
-- 10_Prueba_Restauracion.sql
-- Seccion 3.6 - Prueba de restauracion del respaldo hecho con 09.
--
-- Idea: un respaldo solo sirve si se puede restaurar. Se restaura el dump en
-- un esquema NUEVO y separado (COMB_RESTORE), SIN tocar el esquema COMB, y se
-- comparan las filas de cada tabla.
--
-- Conexion: SYSTEM en FREEPDB1. Ejecutar con F5.
-- Necesita el nombre del archivo dump que mostro el script 09.
-- Al final hay comentado el comando para borrar COMB_RESTORE.
-- Este script no se ejecuto al generarlo: revisar la salida real.
-- ============================================================================

SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE '&'
SET VERIFY OFF
SET LINESIZE 200

ACCEPT archivo_dump PROMPT 'Nombre del archivo dump (ej. COMB_BACKUP_20261216_0200.dmp): '

PROMPT ======================================================================
PROMPT 0. Comprobacion: debe ser SYSTEM en FREEPDB1
PROMPT ======================================================================
DECLARE
    v_usuario VARCHAR2(128) := SYS_CONTEXT('USERENV', 'SESSION_USER');
    v_con     VARCHAR2(128) := SYS_CONTEXT('USERENV', 'CON_NAME');
BEGIN
    IF v_usuario <> 'SYSTEM' OR v_con <> 'FREEPDB1' THEN
        RAISE_APPLICATION_ERROR(-20900, 'Conexion incorrecta: ' || v_usuario || ' en ' || v_con);
    END IF;
    DBMS_OUTPUT.PUT_LINE('OK    conexion correcta: ' || v_usuario || ' en ' || v_con);
END;
/

PROMPT ======================================================================
PROMPT 1. Crear el esquema destino COMB_RESTORE (sin contrasena, no permite conexion)
PROMPT ======================================================================
DECLARE
    v_tbs VARCHAR2(128);
BEGIN
    SELECT DEFAULT_TABLESPACE INTO v_tbs FROM DBA_USERS WHERE USERNAME = 'COMB';
    EXECUTE IMMEDIATE 'CREATE USER COMB_RESTORE NO AUTHENTICATION DEFAULT TABLESPACE '
                      || v_tbs || ' QUOTA UNLIMITED ON ' || v_tbs;
    DBMS_OUTPUT.PUT_LINE('OK    COMB_RESTORE creado en el tablespace ' || v_tbs);
EXCEPTION WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('ERROR al crear COMB_RESTORE (si ya existe es normal): ' || SQLERRM);
END;
/

PROMPT ======================================================================
PROMPT 2. Importar el dump en COMB_RESTORE (COMB no se toca)
PROMPT ======================================================================
DECLARE
    h          NUMBER;
    v_estado   VARCHAR2(30);
    v_marca    VARCHAR2(20) := TO_CHAR(SYSDATE, 'YYYYMMDD_HH24MI');
BEGIN
    h := DBMS_DATAPUMP.OPEN(operation => 'IMPORT', job_mode => 'SCHEMA',
                            job_name  => 'IMP_COMB_' || v_marca);
    DBMS_DATAPUMP.ADD_FILE(h, '&archivo_dump', 'DATA_PUMP_DIR',
                           filetype => DBMS_DATAPUMP.KU$_FILE_TYPE_DUMP_FILE);
    DBMS_DATAPUMP.ADD_FILE(h, 'IMP_COMB_' || v_marca || '.log', 'DATA_PUMP_DIR',
                           filetype => DBMS_DATAPUMP.KU$_FILE_TYPE_LOG_FILE);
    DBMS_DATAPUMP.METADATA_REMAP(h, 'REMAP_SCHEMA', 'COMB', 'COMB_RESTORE');
    DBMS_DATAPUMP.METADATA_FILTER(h, 'EXCLUDE_PATH_EXPR', 'IN (''VIEW'', ''OBJECT_GRANT'')');
    DBMS_DATAPUMP.SET_PARAMETER(h, 'TABLE_EXISTS_ACTION', 'SKIP');
    DBMS_DATAPUMP.START_JOB(h);
    DBMS_DATAPUMP.WAIT_FOR_JOB(h, v_estado);
    DBMS_OUTPUT.PUT_LINE('Estado final de la importacion: ' || v_estado);
    DBMS_OUTPUT.PUT_LINE('LOG: IMP_COMB_' || v_marca || '.log');
EXCEPTION WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('ERROR en la importacion: ' || SQLERRM);
END;
/

PROMPT ======================================================================
PROMPT 3. Comparar filas de cada tabla: COMB (original) contra COMB_RESTORE
PROMPT ======================================================================
DECLARE
    v_a NUMBER; v_b NUMBER; v_ok NUMBER := 0; v_dif NUMBER := 0;
BEGIN
    FOR t IN (SELECT TABLE_NAME FROM DBA_TABLES WHERE OWNER = 'COMB' ORDER BY TABLE_NAME) LOOP
        BEGIN
            EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM COMB.' || t.TABLE_NAME INTO v_a;
            EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM COMB_RESTORE.' || t.TABLE_NAME INTO v_b;
            IF v_a = v_b THEN
                v_ok := v_ok + 1;
                DBMS_OUTPUT.PUT_LINE('OK         ' || RPAD(t.TABLE_NAME, 28) || ' original=' || v_a || ' restaurado=' || v_b);
            ELSE
                v_dif := v_dif + 1;
                DBMS_OUTPUT.PUT_LINE('DIFERENTE  ' || RPAD(t.TABLE_NAME, 28) || ' original=' || v_a || ' restaurado=' || v_b);
            END IF;
        EXCEPTION WHEN OTHERS THEN
            v_dif := v_dif + 1;
            DBMS_OUTPUT.PUT_LINE('ERROR      ' || t.TABLE_NAME || ' -> ' || SQLERRM);
        END;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE('---------------------------------------------');
    DBMS_OUTPUT.PUT_LINE('RESULTADO: ' || v_ok || ' tablas iguales, ' || v_dif || ' con diferencias o errores');
END;
/

PROMPT ======================================================================
PROMPT 4. Objetos restaurados en COMB_RESTORE por tipo
PROMPT ======================================================================
SELECT OBJECT_TYPE, COUNT(*) AS cantidad, SUM(CASE WHEN STATUS = 'VALID' THEN 1 ELSE 0 END) AS validos
  FROM DBA_OBJECTS
 WHERE OWNER = 'COMB_RESTORE'
 GROUP BY OBJECT_TYPE
 ORDER BY OBJECT_TYPE;

-- ============================================================================
-- Resultado esperado: 29 tablas iguales y 0 diferencias. Los 2 triggers y el
-- paquete se restauran tambien. Las vistas y los permisos no se restauran a
-- proposito (apuntan al esquema COMB original).
--
-- LIMPIEZA (cuando termine la evidencia). Quitar el comentario y ejecutar:
-- DROP USER COMB_RESTORE CASCADE;
-- ============================================================================
