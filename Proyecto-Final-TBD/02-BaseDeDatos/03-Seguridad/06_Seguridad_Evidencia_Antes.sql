-- ============================================================================
-- 06_Seguridad_Evidencia_Antes.sql
-- Seccion 3.6 (Seguridad y hardening de Oracle): evidencia "ANTES".
--
-- Solo CONSULTA, no modifica nada. Guardar la salida (captura o SPOOL) y
-- repetir el mismo script al terminar el hardening para la evidencia "DESPUES".
--
-- PARTE A: se ejecuta con el usuario del proyecto (esquema COMB / taller).
-- PARTE B: se ejecuta con un usuario administrador (SYSTEM o SYS en el PDB
--          FREEPDB1). Si no se tiene permiso, esas consultas fallan con
--          ORA-00942: es normal; anotar "sin permiso" en el informe.
-- PARTE C: comandos del sistema operativo (no son SQL), ver comentarios.
--
-- NOTA: este script no se ejecuto al generarlo. Los resultados reales son los
-- que salgan en su base de datos; no se deben inventar valores.
-- ============================================================================

SET PAGESIZE 200
SET LINESIZE 220
SET SERVEROUTPUT ON
SET DEFINE OFF
-- SPOOL evidencia_antes_parteA.txt     (SQL*Plus; en SQL Developer usar captura de pantalla)

PROMPT ======================================================================
PROMPT A. EVIDENCIA CON EL USUARIO DEL PROYECTO
PROMPT ======================================================================

PROMPT A-01 Quien soy, en que base y desde donde
SELECT SYS_CONTEXT('USERENV','SESSION_USER')    AS usuario,
       SYS_CONTEXT('USERENV','CON_NAME')        AS contenedor,
       SYS_CONTEXT('USERENV','DB_NAME')         AS base,
       SYS_CONTEXT('USERENV','IP_ADDRESS')      AS ip_cliente,
       SYS_CONTEXT('USERENV','AUTHENTICATION_METHOD') AS autenticacion
  FROM DUAL;

PROMPT A-02 Roles que tiene mi usuario
SELECT GRANTED_ROLE, ADMIN_OPTION, DEFAULT_ROLE FROM USER_ROLE_PRIVS ORDER BY GRANTED_ROLE;

PROMPT A-03 Privilegios de sistema que tiene mi usuario (directos)
SELECT PRIVILEGE, ADMIN_OPTION FROM USER_SYS_PRIVS ORDER BY PRIVILEGE;

PROMPT A-04 Privilegios de sistema disponibles en la sesion (incluye los de roles)
SELECT PRIVILEGE FROM SESSION_PRIVS ORDER BY PRIVILEGE;

PROMPT A-05 Privilegios sobre objetos que mi usuario OTORGO a otros
SELECT GRANTEE, TABLE_NAME, PRIVILEGE, GRANTABLE
  FROM USER_TAB_PRIVS_MADE
 ORDER BY GRANTEE, TABLE_NAME, PRIVILEGE;
-- Esperado ANTES: normalmente sin filas (nadie mas tiene acceso a las tablas).

PROMPT A-06 Privilegios sobre objetos de OTROS esquemas que mi usuario recibio
SELECT OWNER, TABLE_NAME, PRIVILEGE FROM USER_TAB_PRIVS_RECD ORDER BY OWNER, TABLE_NAME;

PROMPT A-07 Cuenta, perfil y estado de mi usuario
-- (USER_USERS no tiene columna PROFILE; el perfil se ve en la parte B, consulta B-02)
SELECT USERNAME, ACCOUNT_STATUS, EXPIRY_DATE, LOCK_DATE, CREATED
  FROM USER_USERS;

PROMPT A-08 Objetos del esquema por tipo
SELECT OBJECT_TYPE, COUNT(*) AS cantidad
  FROM USER_OBJECTS
 GROUP BY OBJECT_TYPE
 ORDER BY OBJECT_TYPE;

PROMPT A-09 Objetos invalidos (debe ser 0)
SELECT OBJECT_NAME, OBJECT_TYPE, STATUS FROM USER_OBJECTS WHERE STATUS <> 'VALID';

PROMPT A-10 Integridad: restricciones por tipo (P=PK, R=FK, U=UNIQUE, C=CHECK/NOT NULL)
SELECT CONSTRAINT_TYPE, COUNT(*) AS cantidad
  FROM USER_CONSTRAINTS
 GROUP BY CONSTRAINT_TYPE
 ORDER BY CONSTRAINT_TYPE;

PROMPT A-11 Disparadores y su estado
SELECT TRIGGER_NAME, TABLE_NAME, TRIGGERING_EVENT, STATUS FROM USER_TRIGGERS ORDER BY TRIGGER_NAME;

PROMPT A-12 Datos sensibles en el modelo (columnas a proteger)
SELECT TABLE_NAME, COLUMN_NAME, DATA_TYPE
  FROM USER_TAB_COLUMNS
 WHERE (TABLE_NAME = 'PERSONA'          AND COLUMN_NAME IN ('HUELLA_DIGITAL','TELEFONO','CORREO','DIRECCION'))
    OR (TABLE_NAME = 'USUARIO_SISTEMA'  AND COLUMN_NAME IN ('CLAVE_HASH','INTENTOS_FALLIDOS'))
    OR (TABLE_NAME = 'AUDITORIA_GENERAL' AND COLUMN_NAME = 'IP_ORIGEN')
 ORDER BY TABLE_NAME, COLUMN_NAME;

PROMPT A-13 Columnas con cifrado de tabla/columna (TDE de columna). Sin filas = ninguna cifrada
-- (USER_ENCRYPTED_COLUMNS existe en Oracle; si da ORA-00942, anotar "no disponible")
SELECT TABLE_NAME, COLUMN_NAME, ENCRYPTION_ALG FROM USER_ENCRYPTED_COLUMNS;

PROMPT A-14 Contrasenas guardadas en USUARIO_SISTEMA: nunca en texto claro
-- Muestra solo la longitud del valor y si parece un hash; NO imprime la clave.
SELECT NOMBRE_USUARIO, ROL, ESTADO, LENGTH(CLAVE_HASH) AS largo_clave_guardada,
       CASE WHEN CLAVE_HASH LIKE 'HASH_EJEMPLO%' THEN 'EJEMPLO (no es hash real)' ELSE 'revisar' END AS nota
  FROM USUARIO_SISTEMA
 ORDER BY ID_USUARIO;

PROMPT A-15 Usuarios del sistema bloqueados o con intentos fallidos
SELECT NOMBRE_USUARIO, ESTADO, INTENTOS_FALLIDOS, FECHA_ULTIMO_ACCESO, FECHA_CAMBIO_CLAVE
  FROM USUARIO_SISTEMA
 ORDER BY ID_USUARIO;

PROMPT A-16 Auditoria de la aplicacion: acciones registradas por modulo
SELECT MODULO, ACCION, COUNT(*) AS cantidad
  FROM AUDITORIA_GENERAL
 GROUP BY MODULO, ACCION
 ORDER BY MODULO, ACCION;

PROMPT A-17 Prueba de trazabilidad: ventas sin registro de auditoria (debe ser 0 si los triggers existen)
SELECT COUNT(*) AS ventas_sin_auditoria
  FROM VENTA v
 WHERE NOT EXISTS (SELECT 1 FROM AUDITORIA_VENTA a WHERE a.ID_VENTA = v.ID_VENTA);

PROMPT A-18 Prueba de integridad: ventas con combinacion de precio incoherente (debe ser 0)
SELECT COUNT(*) AS ventas_incoherentes
  FROM VENTA
 WHERE (TIPO_PRECIO = 'SUBVENCIONADO' AND HUELLA_VERIFICADA <> 1)
    OR (TIPO_PRECIO = 'INTERNACIONAL' AND ID_PRECIO_DIARIO IS NULL);

PROMPT ======================================================================
PROMPT B. EVIDENCIA CON UN USUARIO ADMINISTRADOR (SYSTEM / SYS en FREEPDB1)
PROMPT ======================================================================

PROMPT B-01 Version y modo de la base
SELECT BANNER_FULL FROM V$VERSION;
SELECT NAME, OPEN_MODE, LOG_MODE FROM V$DATABASE;
SELECT CON_ID, NAME, OPEN_MODE FROM V$PDBS;
-- LOG_MODE = NOARCHIVELOG significa que no hay respaldo en linea posible.

PROMPT B-02 Todos los usuarios de la base y su estado
SELECT USERNAME, ACCOUNT_STATUS, PROFILE, LOCK_DATE, EXPIRY_DATE, ORACLE_MAINTAINED
  FROM DBA_USERS
 ORDER BY ORACLE_MAINTAINED, USERNAME;

PROMPT B-03 Usuarios NO internos de Oracle (los que hay que controlar)
SELECT USERNAME, ACCOUNT_STATUS, PROFILE, CREATED
  FROM DBA_USERS
 WHERE ORACLE_MAINTAINED = 'N'
 ORDER BY USERNAME;

PROMPT B-04 Perfiles y limites de contrasena
SELECT PROFILE, RESOURCE_NAME, LIMIT
  FROM DBA_PROFILES
 WHERE RESOURCE_TYPE = 'PASSWORD'
 ORDER BY PROFILE, RESOURCE_NAME;
-- Revisar sobre todo: FAILED_LOGIN_ATTEMPTS, PASSWORD_LIFE_TIME, PASSWORD_LOCK_TIME,
-- PASSWORD_REUSE_MAX, PASSWORD_VERIFY_FUNCTION.

PROMPT B-05 Usuarios con roles muy poderosos
SELECT GRANTEE, GRANTED_ROLE, ADMIN_OPTION
  FROM DBA_ROLE_PRIVS
 WHERE GRANTED_ROLE IN ('DBA','SYSDBA','RESOURCE','CONNECT','EXP_FULL_DATABASE','IMP_FULL_DATABASE','DATAPUMP_EXP_FULL_DATABASE','DATAPUMP_IMP_FULL_DATABASE')
   AND GRANTEE IN (SELECT USERNAME FROM DBA_USERS WHERE ORACLE_MAINTAINED = 'N')
 ORDER BY GRANTEE, GRANTED_ROLE;

PROMPT B-06 Privilegios de sistema otorgados directamente a usuarios no internos
SELECT GRANTEE, PRIVILEGE, ADMIN_OPTION
  FROM DBA_SYS_PRIVS
 WHERE GRANTEE IN (SELECT USERNAME FROM DBA_USERS WHERE ORACLE_MAINTAINED = 'N')
 ORDER BY GRANTEE, PRIVILEGE;

PROMPT B-07 Privilegios otorgados a PUBLIC sobre objetos del proyecto (debe ser sin filas)
SELECT OWNER, TABLE_NAME, PRIVILEGE
  FROM DBA_TAB_PRIVS
 WHERE GRANTEE = 'PUBLIC'
   AND OWNER IN (SELECT USERNAME FROM DBA_USERS WHERE ORACLE_MAINTAINED = 'N')
 ORDER BY OWNER, TABLE_NAME;

PROMPT B-08 Cuentas con contrasena por defecto conocida
SELECT USERNAME, PRODUCT FROM DBA_USERS_WITH_DEFPWD ORDER BY USERNAME;

PROMPT B-09 Parametros relacionados con seguridad
SELECT NAME, VALUE
  FROM V$PARAMETER
 WHERE NAME IN ('audit_trail','audit_sys_operations','remote_login_passwordfile',
                'sec_case_sensitive_logon','os_authent_prefix','sec_max_failed_login_attempts',
                'sec_return_server_release_banner','remote_os_authent','local_listener')
 ORDER BY NAME;

PROMPT B-10 Estado de la auditoria unificada
SELECT PARAMETER, VALUE FROM V$OPTION WHERE PARAMETER = 'Unified Auditing';
SELECT * FROM AUDIT_UNIFIED_ENABLED_POLICIES ORDER BY POLICY_NAME;

PROMPT B-11 Intentos de conexion fallidos recientes (requiere auditoria unificada)
SELECT EVENT_TIMESTAMP, DBUSERNAME, ACTION_NAME, RETURN_CODE, USERHOST
  FROM UNIFIED_AUDIT_TRAIL
 WHERE ACTION_NAME = 'LOGON' AND RETURN_CODE <> 0
 ORDER BY EVENT_TIMESTAMP DESC
 FETCH FIRST 20 ROWS ONLY;

PROMPT B-12 Cifrado de datos en reposo (TDE): billetera y tablespaces
SELECT WRL_TYPE, STATUS, WALLET_TYPE FROM V$ENCRYPTION_WALLET;
SELECT TABLESPACE_NAME, ENCRYPTED FROM DBA_TABLESPACES ORDER BY TABLESPACE_NAME;

PROMPT B-13 Respaldos conocidos por Oracle (RMAN); sin filas = no hay respaldos RMAN
SELECT START_TIME, STATUS, INPUT_TYPE FROM V$RMAN_BACKUP_JOB_DETAILS ORDER BY START_TIME DESC FETCH FIRST 5 ROWS ONLY;

PROMPT B-14 Directorios de Data Pump disponibles (para respaldo logico)
SELECT DIRECTORY_NAME, DIRECTORY_PATH FROM DBA_DIRECTORIES ORDER BY DIRECTORY_NAME;

-- SPOOL OFF

-- ============================================================================
-- PARTE C. Comprobaciones del sistema operativo / red (ejecutar en la instancia
-- AWS, NO en SQL). Anotar el resultado real en el informe.
--
--  C-01  Puertos escuchando:            ss -tlnp | grep -E '1521|22'
--  C-02  Contenedores y puertos Docker: docker ps --format 'table {{.Names}}\t{{.Ports}}'
--  C-03  Listener dentro del contenedor: docker exec <contenedor> lsnrctl status
--  C-04  Firewall local:                sudo ufw status verbose
--  C-05  Security Group de AWS (consola EC2 > Security Groups > Inbound rules):
--        capturar que puertos estan abiertos y hacia que origen (0.0.0.0/0 es riesgo).
--  C-06  SSH: PasswordAuthentication y PermitRootLogin:
--        sudo grep -E '^(PasswordAuthentication|PermitRootLogin)' /etc/ssh/sshd_config
--  C-07  Permisos de la clave .pem (solo lectura del dueno):  ls -l ruta/clave.pem
--  C-08  Volumen de datos de Oracle y espacio libre: docker inspect <contenedor> | grep -A3 Mounts ; df -h
--
-- NUNCA incluir en el informe ni en el repositorio: la clave .pem, la IP publica
-- completa, ni contrasenas. Tapar esos datos en las capturas.
-- ============================================================================
