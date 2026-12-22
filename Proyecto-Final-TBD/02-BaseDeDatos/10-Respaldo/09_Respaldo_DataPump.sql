-- ============================================================================
-- 09_Respaldo_DataPump.sql
-- Seccion 3.6 - Respaldo logico del esquema COMB con Data Pump.
--
-- Conexion: SYSTEM en FREEPDB1 (Admin_SYSTEM). Ejecutar todo con F5.
-- No modifica ninguna tabla: solo LEE el esquema COMB y escribe un archivo
-- .dmp y un .log en el directorio DATA_PUMP_DIR del servidor (dentro del
-- contenedor de Oracle).
--
-- Por que este respaldo: la base esta en modo NOARCHIVELOG, asi que no se
-- pueden hacer respaldos en linea con RMAN. El respaldo logico (Data Pump)
-- es la opcion viable.
--
-- AVISO: el archivo .dmp contiene TODOS los datos, incluidas huellas y datos
-- personales. Debe guardarse en un lugar privado. NO subirlo a GitHub.
-- Este script no se ejecuto al generarlo: revisar la salida real.
-- ============================================================================

SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE '&'
SET VERIFY OFF
SET LINESIZE 200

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
PROMPT 1. Exportar el esquema COMB (la salida dice el nombre del archivo creado)
PROMPT ======================================================================
DECLARE
    h          NUMBER;
    v_estado   VARCHAR2(30);
    v_marca    VARCHAR2(20) := TO_CHAR(SYSDATE, 'YYYYMMDD_HH24MI');
    v_dump     VARCHAR2(100);
    v_log      VARCHAR2(100);
BEGIN
    v_dump := 'COMB_BACKUP_' || v_marca || '.dmp';
    v_log  := 'COMB_BACKUP_' || v_marca || '.log';

    h := DBMS_DATAPUMP.OPEN(operation => 'EXPORT', job_mode => 'SCHEMA',
                            job_name  => 'EXP_COMB_' || v_marca);
    DBMS_DATAPUMP.ADD_FILE(h, v_dump, 'DATA_PUMP_DIR',
                           filetype => DBMS_DATAPUMP.KU$_FILE_TYPE_DUMP_FILE);
    DBMS_DATAPUMP.ADD_FILE(h, v_log, 'DATA_PUMP_DIR',
                           filetype => DBMS_DATAPUMP.KU$_FILE_TYPE_LOG_FILE);
    DBMS_DATAPUMP.METADATA_FILTER(h, 'SCHEMA_EXPR', 'IN (''COMB'')');
    DBMS_DATAPUMP.START_JOB(h);
    DBMS_DATAPUMP.WAIT_FOR_JOB(h, v_estado);

    DBMS_OUTPUT.PUT_LINE('Estado final del trabajo: ' || v_estado);
    DBMS_OUTPUT.PUT_LINE('ARCHIVO DUMP: ' || v_dump);
    DBMS_OUTPUT.PUT_LINE('ARCHIVO LOG : ' || v_log);
    DBMS_OUTPUT.PUT_LINE('(Anote el nombre del archivo dump: se usa en el script 10)');
END;
/

PROMPT ======================================================================
PROMPT 2. Carpeta del servidor donde quedo el respaldo
PROMPT ======================================================================
SELECT DIRECTORY_NAME, DIRECTORY_PATH FROM DBA_DIRECTORIES WHERE DIRECTORY_NAME = 'DATA_PUMP_DIR';

PROMPT ======================================================================
PROMPT 3. Tamano del dump y lectura del log (escriba el nombre del dump)
PROMPT ======================================================================
ACCEPT archivo_dump PROMPT 'Nombre del archivo dump (ej. COMB_BACKUP_20261216_0200.dmp): '

DECLARE
    v_existe  BOOLEAN;
    v_tamano  NUMBER;
    v_bloque  NUMBER;
    v_log     VARCHAR2(200) := REPLACE('&archivo_dump', '.dmp', '.log');
    v_f       UTL_FILE.FILE_TYPE;
    v_linea   VARCHAR2(1000);
BEGIN
    UTL_FILE.FGETATTR('DATA_PUMP_DIR', '&archivo_dump', v_existe, v_tamano, v_bloque);
    IF v_existe THEN
        DBMS_OUTPUT.PUT_LINE('OK    el dump existe. Tamano en bytes: ' || v_tamano);
    ELSE
        DBMS_OUTPUT.PUT_LINE('ERROR el archivo dump NO existe con ese nombre.');
    END IF;

    DBMS_OUTPUT.PUT_LINE('---------------- contenido del log ----------------');
    v_f := UTL_FILE.FOPEN('DATA_PUMP_DIR', v_log, 'R', 1000);
    BEGIN
        LOOP
            UTL_FILE.GET_LINE(v_f, v_linea);
            DBMS_OUTPUT.PUT_LINE(v_linea);
        END LOOP;
    EXCEPTION WHEN NO_DATA_FOUND THEN
        UTL_FILE.FCLOSE(v_f);
    END;
EXCEPTION WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('ERROR al leer el archivo o el log: ' || SQLERRM);
END;
/

-- ============================================================================
-- Resultado esperado: estado final COMPLETED, el dump existe con tamano mayor
-- que 0, y el log termina con "Job ... successfully completed".
-- ============================================================================
