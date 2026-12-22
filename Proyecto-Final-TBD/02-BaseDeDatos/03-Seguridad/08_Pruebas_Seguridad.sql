-- ============================================================================
-- 08_Pruebas_Seguridad.sql
-- Pruebas manuales de los usuarios creados por 07_Seguridad_Hardening.sql.
--
-- IMPORTANTE: cada bloque se ejecuta con una CONEXION DIFERENTE (una conexion
-- nueva en SQL Developer por cada usuario: USR_APP, USR_ANALISTA, USR_AUDITOR,
-- servicio FREEPDB1, mismo tunel SSH). Seleccionar solo el bloque del usuario
-- y pulsar F5. Guardar la salida como evidencia DESPUES.
--
-- Cada prueba indica el resultado ESPERADO. Un error ORA-00942 o ORA-01031
-- en las pruebas marcadas "debe fallar" es el resultado CORRECTO.
-- No se ejecuto al generarlo: anotar el resultado real.
-- ============================================================================

SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF

-- ============================================================================
-- BLOQUE 1: conectado como USR_APP
-- ============================================================================
-- 1.1 Quien soy
SELECT SYS_CONTEXT('USERENV', 'SESSION_USER') AS usuario FROM DUAL;          -- esperado: USR_APP

-- 1.2 Roles activos
SELECT * FROM SESSION_ROLES;                                                 -- esperado: ROL_APP

-- 1.3 Leer una tabla de negocio: debe fallar
SELECT * FROM COMB.VENTA;                                                    -- esperado: ORA-00942 (debe fallar)

-- 1.4 Leer datos personales: debe fallar
SELECT * FROM COMB.PERSONA;                                                  -- esperado: ORA-00942 (debe fallar)

-- 1.5 Borrar directamente: debe fallar
DELETE FROM COMB.VENTA;                                                      -- esperado: ORA-00942 (debe fallar)

-- 1.6 Leer un catalogo permitido: debe funcionar
SELECT COUNT(*) AS combustibles FROM COMB.COMBUSTIBLE;                       -- esperado: 5

-- 1.7 Registrar una venta con PKG_API (requiere haber ejecutado 11 y 12): debe funcionar
--     Usa el usuario del sistema 2 (cajero1, estacion 1), un dispensador de la estacion 1 y personas de 03.
DECLARE
    v_est VARCHAR2(20); v_msg VARCHAR2(400); v_v1 NUMBER; v_v2 NUMBER; v_al VARCHAR2(200);
BEGIN
    COMB.PKG_API.registrar_venta(2, 1, '1000001', '1234ABC', 10, 1,
        TIMESTAMP '2026-12-16 09:00:00', v_est, v_msg, v_v1, v_v2, v_al);
    DBMS_OUTPUT.PUT_LINE('Estado=' || v_est || ' | ' || v_msg || ' | venta=' || v_v1);
    ROLLBACK;                       -- no dejar la venta de prueba
END;
/
-- esperado: Estado=OK, venta con un numero (la auditoria tambien se revierte por el ROLLBACK)

-- 1.8 Llamar directamente a PKG_OPERACIONES: debe fallar (12 le quito el permiso a ROL_APP)
DECLARE
    v_est VARCHAR2(20); v_msg VARCHAR2(400); v_v1 NUMBER; v_v2 NUMBER;
BEGIN
    COMB.PKG_OPERACIONES.registrar_venta(2, 1, '1000001', '1234ABC', 10, 1,
        TIMESTAMP '2026-12-16 09:00:00', v_est, v_msg, v_v1, v_v2);
    ROLLBACK;
END;
/
-- esperado: PLS-00201 'COMB.PKG_OPERACIONES' se debe declarar (debe fallar)

-- ============================================================================
-- BLOQUE 2: conectado como USR_ANALISTA
-- ============================================================================
SELECT SYS_CONTEXT('USERENV', 'SESSION_USER') AS usuario FROM DUAL;          -- esperado: USR_ANALISTA

-- 2.1 Tabla de personas completa: debe fallar
SELECT HUELLA_DIGITAL FROM COMB.PERSONA;                                     -- esperado: ORA-00942 (debe fallar)

-- 2.2 Vista enmascarada: debe funcionar y mostrar telefono y correo enmascarados
SELECT CI, NOMBRE, TELEFONO, CORREO FROM COMB.V_PERSONA_ENMASCARADA;         -- esperado: 12 filas, telefono tipo *****001

-- 2.3 Ventas anonimizadas: debe funcionar (puede dar 0 filas si aun no hay ventas)
SELECT ID_VENTA, TIPO_PRECIO, MONTO_TOTAL, ID_COMPRADOR_ANON FROM COMB.V_VENTA_ANALISIS FETCH FIRST 5 ROWS ONLY;

-- 2.4 Ejecutar el paquete: debe fallar
DECLARE
    v_est VARCHAR2(20); v_msg VARCHAR2(400); v_id NUMBER;
BEGIN
    COMB.PKG_OPERACIONES.registrar_despacho(5, 1, 'CIS-001', 4, 1, 100, NULL, v_est, v_msg, v_id);
    ROLLBACK;
END;
/
-- esperado: PLS-00201 'COMB.PKG_OPERACIONES' se debe declarar (debe fallar)

-- ============================================================================
-- BLOQUE 3: conectado como USR_AUDITOR
-- ============================================================================
SELECT SYS_CONTEXT('USERENV', 'SESSION_USER') AS usuario FROM DUAL;          -- esperado: USR_AUDITOR

-- 3.1 Leer auditoria: debe funcionar
SELECT MODULO, ACCION, COUNT(*) AS cantidad FROM COMB.AUDITORIA_GENERAL GROUP BY MODULO, ACCION;

-- 3.2 Leer usuarios sin la clave: debe funcionar
SELECT NOMBRE_USUARIO, ROL, ESTADO FROM COMB.V_USUARIO_SISTEMA_SEGURA;       -- esperado: 5 filas

-- 3.3 Leer la tabla con las claves: debe fallar
SELECT CLAVE_HASH FROM COMB.USUARIO_SISTEMA;                                 -- esperado: ORA-00942 (debe fallar)

-- 3.4 Modificar la auditoria: debe fallar
DELETE FROM COMB.AUDITORIA_GENERAL;                                          -- esperado: ORA-00942 (debe fallar)

-- ============================================================================
-- BLOQUE 4 (opcional): bloqueo por intentos fallidos
-- En una conexion nueva con USR_AUDITOR, escribir 5 veces una contrasena
-- INCORRECTA. Al sexto intento correcto, esperado: ORA-28000 (cuenta bloqueada
-- por 1 dia). Para desbloquear, desde SYSTEM:
--   ALTER USER USR_AUDITOR ACCOUNT UNLOCK;
-- ============================================================================
