-- ============================================================================
-- 14_Asignar_Clave_Usuario_App.sql
-- Asigna una contrasena REAL a un usuario del sistema (admin1, cajero1, etc.)
-- para poder iniciar sesion en la interfaz web. Los usuarios de ejemplo de 03
-- tienen un hash falso y no pueden entrar.
--
-- Conectado como COMB (F5). Pide dos valores, cada uno UNA sola vez y en este orden:
--   usuario  -> nombre de usuario del sistema, por ejemplo admin1
--   clave    -> la contrasena que usted elija (minimo 8 caracteres)
-- La contrasena NO se guarda en texto plano: PKG_API.generar_hash guarda
-- SHA256:sal:hash. No escriba la contrasena en el chat ni en el repositorio.
-- Repetir el script para cada usuario que quiera usar (admin1, cajero1,
-- despacho1, supervisor1, auditor1).
-- No se pudo ejecutar al generarlo: anotar el resultado real.
-- ============================================================================

SET DEFINE ON
SET VERIFY OFF
SET SERVEROUTPUT ON SIZE UNLIMITED

-- Cada ACCEPT abre UNA sola ventana. Orden: primero el usuario, luego la clave.
ACCEPT usuario PROMPT 'Nombre de usuario del sistema (ejemplo: admin1): '
ACCEPT clave   PROMPT 'Contrasena nueva (minimo 8 caracteres): ' HIDE

DECLARE
    v_n NUMBER;
BEGIN
    IF LENGTH('&clave') < 8 THEN
        RAISE_APPLICATION_ERROR(-20123, 'La contrasena debe tener al menos 8 caracteres.');
    END IF;
    UPDATE usuario_sistema
       SET clave_hash = PKG_API.generar_hash('&clave'),
           intentos_fallidos = 0,
           estado = 'ACTIVO',
           fecha_cambio_clave = SYSDATE
     WHERE LOWER(nombre_usuario) = LOWER('&usuario');
    v_n := SQL%ROWCOUNT;
    IF v_n = 0 THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('No existe el usuario indicado. No se cambio nada.');
    ELSE
        COMMIT;
        DBMS_OUTPUT.PUT_LINE('Contrasena asignada al usuario &usuario.');
    END IF;
END;
/

-- Verificacion: debe mostrar el usuario, estado ACTIVO, 0 intentos y un hash que empieza con SHA256:
SELECT NOMBRE_USUARIO, ROL, ESTADO, INTENTOS_FALLIDOS, SUBSTR(CLAVE_HASH, 1, 7) AS INICIO_HASH
  FROM USUARIO_SISTEMA
 ORDER BY ID_USUARIO;

UNDEFINE clave
UNDEFINE usuario
