-- ============================================================================
-- 07_Seguridad_Hardening.sql
-- Seccion 3.6 - Seguridad y hardening de Oracle (puntos 1 a 6 del plan).
--
-- COMO EJECUTAR
--   * Conexion: SYSTEM en el servicio FREEPDB1 (conexion Admin_SYSTEM).
--   * Abrir el archivo y pulsar F5 (Ejecutar script), con todo el texto.
--   * El script pedira 3 contrasenas (una por usuario nuevo) en ventanas
--     emergentes. NO se escriben en este archivo ni en el repositorio.
--     Reglas: minimo 12 caracteres, con mayuscula, minuscula, numero y un
--     simbolo; NO usar & " ' ni espacios; no incluir el nombre del usuario.
--   * Ver los resultados en "Salida de DBMS" y en "Salida de script".
--   * Si se ejecuta dos veces, los objetos que ya existen mostraran ERROR
--     "ya existe": es normal y no es grave.
--
-- QUE HACE (no modifica a COMB, ni cambia la contrasena ni el perfil de
-- COMB o SYSTEM):
--   1. Perfil de contrasenas PERFIL_PROYECTO.
--   2. Roles de minimo privilegio: ROL_APP, ROL_ANALISTA, ROL_AUDITOR.
--   3. Usuarios nuevos: USR_APP, USR_ANALISTA, USR_AUDITOR.
--   4. Vistas con datos enmascarados (en el esquema COMB).
--   5. Politicas de auditoria de Oracle (auditoria unificada).
--   6. Revoca INHERIT PRIVILEGES de PUBLIC sobre COMB.
--   Al final hay consultas de verificacion y, comentado, el script para
--   deshacer todo.
--
-- NOTA: este script no se ejecuto al generarlo. Revisar la salida real.
-- ============================================================================

SET ECHO OFF
SET VERIFY OFF
SET DEFINE '&'
SET SERVEROUTPUT ON SIZE UNLIMITED
SET LINESIZE 200
SET PAGESIZE 200

-- Pedir las contrasenas (se usan solo para crear los usuarios)
ACCEPT clave_app      PROMPT 'Contrasena para USR_APP: '
ACCEPT clave_analista PROMPT 'Contrasena para USR_ANALISTA: '
ACCEPT clave_auditor  PROMPT 'Contrasena para USR_AUDITOR: '

PROMPT ======================================================================
PROMPT 0. Comprobacion de seguridad: debe ser SYSTEM en FREEPDB1
PROMPT ======================================================================
DECLARE
    v_usuario VARCHAR2(128) := SYS_CONTEXT('USERENV', 'SESSION_USER');
    v_con     VARCHAR2(128) := SYS_CONTEXT('USERENV', 'CON_NAME');
BEGIN
    IF v_usuario <> 'SYSTEM' OR v_con <> 'FREEPDB1' THEN
        RAISE_APPLICATION_ERROR(-20900,
            'Conexion incorrecta: usuario=' || v_usuario || ' contenedor=' || v_con
            || '. Use SYSTEM en FREEPDB1.');
    END IF;
    DBMS_OUTPUT.PUT_LINE('OK    conexion correcta: ' || v_usuario || ' en ' || v_con);
END;
/

DECLARE
    PROCEDURE ejecutar (p_etiqueta VARCHAR2, p_sql VARCHAR2) IS
    BEGIN
        EXECUTE IMMEDIATE p_sql;
        DBMS_OUTPUT.PUT_LINE('OK    ' || p_etiqueta);
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('ERROR ' || p_etiqueta || ' -> ' || SQLERRM);
    END ejecutar;
BEGIN
    DBMS_OUTPUT.PUT_LINE('---- 1. Perfil de contrasenas ----');
    ejecutar('CREATE PROFILE PERFIL_PROYECTO',
        'CREATE PROFILE PERFIL_PROYECTO LIMIT '
        || 'FAILED_LOGIN_ATTEMPTS 5 '
        || 'PASSWORD_LOCK_TIME 1 '
        || 'PASSWORD_LIFE_TIME 90 '
        || 'PASSWORD_GRACE_TIME 5 '
        || 'PASSWORD_REUSE_MAX 20 '
        || 'PASSWORD_REUSE_TIME 365 '
        || 'INACTIVE_ACCOUNT_TIME 120 '
        || 'PASSWORD_VERIFY_FUNCTION ORA12C_VERIFY_FUNCTION');

    DBMS_OUTPUT.PUT_LINE('---- 2. Roles de minimo privilegio ----');
    ejecutar('CREATE ROLE ROL_APP',      'CREATE ROLE ROL_APP');
    ejecutar('CREATE ROLE ROL_ANALISTA', 'CREATE ROLE ROL_ANALISTA');
    ejecutar('CREATE ROLE ROL_AUDITOR',  'CREATE ROLE ROL_AUDITOR');

    DBMS_OUTPUT.PUT_LINE('---- 4. Vistas con datos protegidos (esquema COMB) ----');
    ejecutar('VIEW V_PERSONA_ENMASCARADA', q'[CREATE OR REPLACE VIEW COMB.V_PERSONA_ENMASCARADA AS
        SELECT CI, NOMBRE, APELLIDO,
               CASE WHEN TELEFONO IS NULL THEN NULL ELSE '*****' || SUBSTR(TELEFONO, -3) END AS TELEFONO,
               CASE WHEN CORREO IS NULL OR INSTR(CORREO, '@') = 0 THEN NULL
                    ELSE SUBSTR(CORREO, 1, 2) || '***' || SUBSTR(CORREO, INSTR(CORREO, '@')) END AS CORREO,
               ESTADO
          FROM COMB.PERSONA]');

    ejecutar('VIEW V_VENTA_ANALISIS', q'[CREATE OR REPLACE VIEW COMB.V_VENTA_ANALISIS AS
        SELECT v.ID_VENTA, v.FECHA_HORA, e.ID_ESTACION, e.DEPARTAMENTO,
               c.TIPO AS COMBUSTIBLE, c.GRUPO,
               v.CANTIDAD, v.TIPO_PRECIO, v.PRECIO_UNITARIO, v.MONTO_TOTAL, v.HUELLA_VERIFICADA,
               CASE WHEN v.ID_REGLA_BIDON IS NULL THEN 'VEHICULO' ELSE 'BIDON' END AS ORIGEN,
               RAWTOHEX(STANDARD_HASH(v.CI_COMPRADOR, 'SHA256')) AS ID_COMPRADOR_ANON
          FROM COMB.VENTA v
          JOIN COMB.DISPENSADOR d       ON d.ID_DISPENSADOR = v.ID_DISPENSADOR
          JOIN COMB.SURTIDOR s          ON s.ID_SURTIDOR    = d.ID_SURTIDOR
          JOIN COMB.ESTACION_SERVICIO e ON e.ID_ESTACION    = s.ID_ESTACION
          JOIN COMB.COMBUSTIBLE c       ON c.ID_COMBUSTIBLE = d.ID_COMBUSTIBLE]');

    ejecutar('VIEW V_USUARIO_SISTEMA_SEGURA', q'[CREATE OR REPLACE VIEW COMB.V_USUARIO_SISTEMA_SEGURA AS
        SELECT ID_USUARIO, CI, NOMBRE_USUARIO, ROL, ESTADO, INTENTOS_FALLIDOS,
               FECHA_ULTIMO_ACCESO, ID_ESTACION, ID_PLANTA, FECHA_CREACION, FECHA_CAMBIO_CLAVE
          FROM COMB.USUARIO_SISTEMA]');

    DBMS_OUTPUT.PUT_LINE('---- 2b. Permisos de ROL_APP: solo ejecutar el paquete y leer catalogos ----');
    ejecutar('GRANT EXECUTE PKG_OPERACIONES -> ROL_APP', 'GRANT EXECUTE ON COMB.PKG_OPERACIONES TO ROL_APP');
    FOR t IN (SELECT column_value AS nombre FROM TABLE(SYS.ODCIVARCHAR2LIST(
                  'COMBUSTIBLE', 'ESTACION_SERVICIO', 'SURTIDOR', 'DISPENSADOR',
                  'TIPO_VEHICULO', 'TIPO_SERVICIO'))) LOOP
        ejecutar('GRANT SELECT ' || t.nombre || ' -> ROL_APP', 'GRANT SELECT ON COMB.' || t.nombre || ' TO ROL_APP');
    END LOOP;

    DBMS_OUTPUT.PUT_LINE('---- 2c. Permisos de ROL_ANALISTA: solo vistas protegidas y catalogos ----');
    FOR t IN (SELECT column_value AS nombre FROM TABLE(SYS.ODCIVARCHAR2LIST(
                  'V_PERSONA_ENMASCARADA', 'V_VENTA_ANALISIS', 'COMBUSTIBLE',
                  'ESTACION_SERVICIO', 'TIPO_VEHICULO', 'TIPO_SERVICIO'))) LOOP
        ejecutar('GRANT SELECT ' || t.nombre || ' -> ROL_ANALISTA', 'GRANT SELECT ON COMB.' || t.nombre || ' TO ROL_ANALISTA');
    END LOOP;

    DBMS_OUTPUT.PUT_LINE('---- 2d. Permisos de ROL_AUDITOR: solo lectura de auditoria y alertas ----');
    FOR t IN (SELECT column_value AS nombre FROM TABLE(SYS.ODCIVARCHAR2LIST(
                  'AUDITORIA_GENERAL', 'AUDITORIA_VENTA', 'AUDITORIA_DESPACHO',
                  'ALERTA', 'V_USUARIO_SISTEMA_SEGURA'))) LOOP
        ejecutar('GRANT SELECT ' || t.nombre || ' -> ROL_AUDITOR', 'GRANT SELECT ON COMB.' || t.nombre || ' TO ROL_AUDITOR');
    END LOOP;

    DBMS_OUTPUT.PUT_LINE('---- 3. Usuarios nuevos (las contrasenas no se imprimen) ----');
    ejecutar('CREATE USER USR_APP',
        'CREATE USER USR_APP IDENTIFIED BY "&clave_app" PROFILE PERFIL_PROYECTO');
    ejecutar('CREATE USER USR_ANALISTA',
        'CREATE USER USR_ANALISTA IDENTIFIED BY "&clave_analista" PROFILE PERFIL_PROYECTO');
    ejecutar('CREATE USER USR_AUDITOR',
        'CREATE USER USR_AUDITOR IDENTIFIED BY "&clave_auditor" PROFILE PERFIL_PROYECTO');

    ejecutar('GRANT CREATE SESSION TO USR_APP',      'GRANT CREATE SESSION TO USR_APP');
    ejecutar('GRANT CREATE SESSION TO USR_ANALISTA', 'GRANT CREATE SESSION TO USR_ANALISTA');
    ejecutar('GRANT CREATE SESSION TO USR_AUDITOR',  'GRANT CREATE SESSION TO USR_AUDITOR');
    ejecutar('GRANT ROL_APP TO USR_APP',             'GRANT ROL_APP TO USR_APP');
    ejecutar('GRANT ROL_ANALISTA TO USR_ANALISTA',   'GRANT ROL_ANALISTA TO USR_ANALISTA');
    ejecutar('GRANT ROL_AUDITOR TO USR_AUDITOR',     'GRANT ROL_AUDITOR TO USR_AUDITOR');

    DBMS_OUTPUT.PUT_LINE('---- 5. Politicas de auditoria (auditoria unificada) ----');
    ejecutar('AUDIT POLICY ORA_LOGON_FAILURES', 'AUDIT POLICY ORA_LOGON_FAILURES');
    ejecutar('AUDIT POLICY ORA_ACCOUNT_MGMT',   'AUDIT POLICY ORA_ACCOUNT_MGMT');
    ejecutar('CREATE AUDIT POLICY POL_MODIF_VENTA_DESPACHO',
        'CREATE AUDIT POLICY POL_MODIF_VENTA_DESPACHO ACTIONS '
        || 'UPDATE ON COMB.VENTA, DELETE ON COMB.VENTA, '
        || 'UPDATE ON COMB.DESPACHO, DELETE ON COMB.DESPACHO');
    ejecutar('AUDIT POLICY POL_MODIF_VENTA_DESPACHO', 'AUDIT POLICY POL_MODIF_VENTA_DESPACHO');

    DBMS_OUTPUT.PUT_LINE('---- 6. Revocar INHERIT PRIVILEGES de PUBLIC sobre COMB ----');
    ejecutar('REVOKE INHERIT PRIVILEGES ON USER COMB FROM PUBLIC',
             'REVOKE INHERIT PRIVILEGES ON USER COMB FROM PUBLIC');
END;
/

PROMPT ======================================================================
PROMPT VERIFICACION (guardar esta salida como evidencia DESPUES)
PROMPT ======================================================================

PROMPT V-01 Usuarios nuevos y su perfil
SELECT USERNAME, ACCOUNT_STATUS, PROFILE, CREATED
  FROM DBA_USERS
 WHERE USERNAME IN ('USR_APP', 'USR_ANALISTA', 'USR_AUDITOR', 'COMB')
 ORDER BY USERNAME;

PROMPT V-02 Limites del perfil PERFIL_PROYECTO
SELECT RESOURCE_NAME, LIMIT FROM DBA_PROFILES
 WHERE PROFILE = 'PERFIL_PROYECTO' AND RESOURCE_TYPE = 'PASSWORD'
 ORDER BY RESOURCE_NAME;

PROMPT V-03 Roles asignados a los usuarios nuevos
SELECT GRANTEE, GRANTED_ROLE FROM DBA_ROLE_PRIVS
 WHERE GRANTEE IN ('USR_APP', 'USR_ANALISTA', 'USR_AUDITOR')
 ORDER BY GRANTEE, GRANTED_ROLE;

PROMPT V-04 Permisos sobre objetos de cada rol
SELECT GRANTEE, TABLE_NAME, PRIVILEGE FROM DBA_TAB_PRIVS
 WHERE GRANTEE IN ('ROL_APP', 'ROL_ANALISTA', 'ROL_AUDITOR') AND OWNER = 'COMB'
 ORDER BY GRANTEE, TABLE_NAME, PRIVILEGE;

PROMPT V-05 Privilegios de sistema de los usuarios nuevos (solo CREATE SESSION)
SELECT GRANTEE, PRIVILEGE FROM DBA_SYS_PRIVS
 WHERE GRANTEE IN ('USR_APP', 'USR_ANALISTA', 'USR_AUDITOR', 'ROL_APP', 'ROL_ANALISTA', 'ROL_AUDITOR')
 ORDER BY GRANTEE, PRIVILEGE;

PROMPT V-06 Politicas de auditoria activas
SELECT * FROM AUDIT_UNIFIED_ENABLED_POLICIES ORDER BY POLICY_NAME;

PROMPT V-07 PUBLIC ya no tiene INHERIT PRIVILEGES sobre COMB (debe ser sin filas)
SELECT GRANTEE, TABLE_NAME, PRIVILEGE FROM DBA_TAB_PRIVS
 WHERE GRANTEE = 'PUBLIC' AND PRIVILEGE = 'INHERIT PRIVILEGES' AND TABLE_NAME = 'COMB';

-- ============================================================================
-- COMO DESHACER TODO (solo si hace falta). Quitar los comentarios y ejecutar
-- como SYSTEM en FREEPDB1.
--
-- NOAUDIT POLICY POL_MODIF_VENTA_DESPACHO;
-- DROP AUDIT POLICY POL_MODIF_VENTA_DESPACHO;
-- NOAUDIT POLICY ORA_ACCOUNT_MGMT;
-- NOAUDIT POLICY ORA_LOGON_FAILURES;
-- GRANT INHERIT PRIVILEGES ON USER COMB TO PUBLIC;
-- DROP USER USR_APP;
-- DROP USER USR_ANALISTA;
-- DROP USER USR_AUDITOR;
-- DROP ROLE ROL_APP;
-- DROP ROLE ROL_ANALISTA;
-- DROP ROLE ROL_AUDITOR;
-- DROP PROFILE PERFIL_PROYECTO;
-- DROP VIEW COMB.V_PERSONA_ENMASCARADA;
-- DROP VIEW COMB.V_VENTA_ANALISIS;
-- DROP VIEW COMB.V_USUARIO_SISTEMA_SEGURA;
-- ============================================================================
