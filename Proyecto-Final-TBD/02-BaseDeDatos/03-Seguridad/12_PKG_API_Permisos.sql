-- ============================================================================
-- 12_PKG_API_Permisos.sql
-- Permisos de la aplicacion: USR_APP (por medio de ROL_APP) solo puede EJECUTAR
-- PKG_API y leer algunos catalogos. Se le QUITA el acceso directo a
-- PKG_OPERACIONES, porque llamarlo directo se saltaria la validacion de rol y
-- de alcance que hace PKG_API.
--
-- Ejecutar conectado como COMB, DESPUES de 07 (ROL_APP existe) y 11 (PKG_API).
-- NO cambia contrasenas, perfiles ni usuarios existentes.
-- No se pudo ejecutar al generarlo: anotar el resultado real.
-- ============================================================================

SET SERVEROUTPUT ON SIZE UNLIMITED

-- 1. La aplicacion ejecuta solo PKG_API
GRANT EXECUTE ON COMB.PKG_API TO ROL_APP;

-- 2. Se quita el acceso directo a PKG_OPERACIONES (si no estaba concedido, Oracle avisa ORA-01927: es inofensivo)
REVOKE EXECUTE ON COMB.PKG_OPERACIONES FROM ROL_APP;

-- 3. La vista segura de usuarios ahora incluye ID_PLANTA (por si 07 se ejecuto antes del cambio)
CREATE OR REPLACE VIEW COMB.V_USUARIO_SISTEMA_SEGURA AS
    SELECT ID_USUARIO, CI, NOMBRE_USUARIO, ROL, ESTADO, INTENTOS_FALLIDOS,
           FECHA_ULTIMO_ACCESO, ID_ESTACION, ID_PLANTA, FECHA_CREACION, FECHA_CAMBIO_CLAVE
      FROM COMB.USUARIO_SISTEMA;

-- ============================================================================
-- VERIFICACION
-- ============================================================================

-- V1. Permisos de objeto de ROL_APP. Esperado: PKG_API (EXECUTE) y los 6 catalogos (SELECT);
--     NO debe aparecer PKG_OPERACIONES.
SELECT TABLE_NAME, PRIVILEGE
  FROM DBA_TAB_PRIVS
 WHERE GRANTEE = 'ROL_APP'
 ORDER BY TABLE_NAME;

-- V2. Que USR_APP tiene el rol. Esperado: 1 fila (ROL_APP)
SELECT GRANTED_ROLE FROM DBA_ROLE_PRIVS WHERE GRANTEE = 'USR_APP';

-- V3. Estado del paquete. Esperado: VALID
SELECT OBJECT_NAME, OBJECT_TYPE, STATUS FROM DBA_OBJECTS
 WHERE OWNER = 'COMB' AND OBJECT_NAME IN ('PKG_API', 'PKG_OPERACIONES') ORDER BY 1, 2;
