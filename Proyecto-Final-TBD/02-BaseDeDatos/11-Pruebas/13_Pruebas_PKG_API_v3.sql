-- ============================================================================
-- 13_Pruebas_PKG_API.sql (v3: crear surtidor ahora exige FAMILIA)
-- Pruebas de PKG_API. Se ejecuta conectado como COMB (F5). Crea usuarios y datos
-- temporales (T-2001, T-2002, T-2003, Y01) y al final hace ROLLBACK: no deja nada.
-- Requiere: 01 -> 03 -> 04 -> 11 ejecutados. (12 no es necesario para estas pruebas.)
--
-- Cada prueba imprime OK o FALLA. Al final: resumen. No se pudo ejecutar al
-- generarlo: anotar el resultado real.
-- Usuarios de 03: 1 admin1 | 2 cajero1 (estacion 1) | 3 auditor1 | 4 supervisor1 | 5 despacho1 (planta 1)
-- ============================================================================

SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF

DECLARE
    v_ok    NUMBER := 0;
    v_fail  NUMBER := 0;
    c       SYS_REFCURSOR;
    c2      SYS_REFCURSOR;
    c3      SYS_REFCURSOR;
    c4      SYS_REFCURSOR;
    c5      SYS_REFCURSOR;
    v_est   VARCHAR2(30);
    v_msg   VARCHAR2(500);
    v_n     NUMBER;
    v_m     NUMBER;
    v_id    NUMBER;
    v_id2   NUMBER;
    v_al    VARCHAR2(200);
    v_a     NUMBER;
    v_b     NUMBER;
    v_cant  NUMBER;
    v_rol   VARCHAR2(30);
    v_adm_est NUMBER;
    v_surt  NUMBER;
    v_clave CONSTANT VARCHAR2(30) := 'Prueba2026!';

    PROCEDURE res (p_id VARCHAR2, p_desc VARCHAR2, p_cond BOOLEAN, p_info VARCHAR2 DEFAULT NULL) IS
    BEGIN
        IF p_cond THEN
            v_ok := v_ok + 1;
            DBMS_OUTPUT.PUT_LINE('OK    ' || p_id || ' ' || p_desc);
        ELSE
            v_fail := v_fail + 1;
            DBMS_OUTPUT.PUT_LINE('FALLA ' || p_id || ' ' || p_desc || ' ' || p_info);
        END IF;
    END res;

    -- cuenta filas de un cursor y lo cierra
    FUNCTION filas (p_c IN OUT SYS_REFCURSOR) RETURN NUMBER IS
        h NUMBER; n NUMBER := 0;
    BEGIN
        h := DBMS_SQL.TO_CURSOR_NUMBER(p_c);
        WHILE DBMS_SQL.FETCH_ROWS(h) > 0 LOOP n := n + 1; END LOOP;
        DBMS_SQL.CLOSE_CURSOR(h);
        RETURN n;
    END filas;

    -- listar: devuelve el codigo ORA-20xxx (0 si funciono) y el numero de filas
    PROCEDURE lis (p_uid NUMBER, p_conj VARCHAR2, p_fil VARCHAR2, p_cod OUT NUMBER, p_n OUT NUMBER) IS
        cc SYS_REFCURSOR;
    BEGIN
        p_cod := 0; p_n := NULL;
        PKG_API.listar(p_uid, p_conj, p_fil, cc);
        p_n := filas(cc);
    EXCEPTION WHEN OTHERS THEN
        p_cod := SQLCODE;
    END lis;

    PROCEDURE guar (p_uid NUMBER, p_ent VARCHAR2, p_acc VARCHAR2, p_clave VARCHAR2, p_datos VARCHAR2) IS
    BEGIN
        PKG_API.guardar(p_uid, p_ent, p_acc, p_clave, p_datos, v_est, v_msg);
    END guar;

    PROCEDURE login (p_usu VARCHAR2, p_cla VARCHAR2) IS
        cc SYS_REFCURSOR;
    BEGIN
        PKG_API.iniciar_sesion(p_usu, p_cla, '127.0.0.1', v_est, v_msg, cc);
        v_n := filas(cc);
    END login;

    PROCEDURE todos (p_id VARCHAR2, p_uid NUMBER, p_lista VARCHAR2) IS
        v_cod NUMBER; v_nf NUMBER; v_item VARCHAR2(50); v_i NUMBER := 1; v_malos VARCHAR2(500) := '';
    BEGIN
        LOOP
            v_item := REGEXP_SUBSTR(p_lista, '[^,]+', 1, v_i);
            EXIT WHEN v_item IS NULL;
            lis(p_uid, v_item, '{"modulo":"VENTA","id_auditoria":1}', v_cod, v_nf);
            IF v_cod <> 0 THEN v_malos := v_malos || v_item || '(' || v_cod || ') '; END IF;
            v_i := v_i + 1;
        END LOOP;
        res(p_id, 'todos los conjuntos permitidos al rol se consultan sin error', v_malos IS NULL, v_malos);
    END todos;

    FUNCTION cod_proc_venta (p_uid NUMBER, p_disp NUMBER) RETURN NUMBER IS
    BEGIN
        PKG_API.registrar_venta(p_uid, p_disp, 'Y01', 'YT-01', 5, 1, NULL, v_est, v_msg, v_id, v_id2, v_al);
        RETURN 0;
    EXCEPTION WHEN OTHERS THEN RETURN SQLCODE;
    END cod_proc_venta;

BEGIN
    DBMS_OUTPUT.PUT_LINE('=== Pruebas PKG_API ===');

    -- Datos temporales
    INSERT INTO persona (ci, nombre, apellido) VALUES ('T-2001', 'LOGIN', 'PRUEBA');
    INSERT INTO persona (ci, nombre, apellido) VALUES ('T-2002', 'ADMEST', 'PRUEBA');
    INSERT INTO usuario_sistema (ci, nombre_usuario, clave_hash, rol)
    VALUES ('T-2001', 'login_prueba', PKG_API.generar_hash(v_clave), 'ADMIN_SISTEMA');
    INSERT INTO usuario_sistema (ci, nombre_usuario, clave_hash, rol, id_estacion)
    VALUES ('T-2002', 'admest_prueba', PKG_API.generar_hash(v_clave), 'ADMIN_ESTACION', 1)
    RETURNING id_usuario INTO v_adm_est;
    INSERT INTO persona (ci, nombre, apellido) VALUES ('Y01', 'CLIENTE', 'PRUEBA');
    INSERT INTO vehiculo (placa_vehiculo, ci, id_tipo_vehiculo) VALUES ('YT-01', 'Y01', 1);
    INSERT INTO ruat (placa_vehiculo, marca, modelo, capacidad_tanque, id_tipo_servicio, ci_propietario, id_combustible)
    VALUES ('YT-01', 'PRUEBA', 'PRUEBA', 50, 1, 'Y01', 1);

    ------------------------------------------------------------------
    -- L: hash y sesion
    ------------------------------------------------------------------
    res('L-01', 'generar_hash tiene el formato SHA256:sal:hash',
        REGEXP_LIKE(PKG_API.generar_hash('abc'), '^SHA256:[0-9A-F]{64}:[0-9A-F]{64}$'));
    res('L-01b', 'dos hashes de la misma clave son distintos (sal)', PKG_API.generar_hash('abc') <> PKG_API.generar_hash('abc'));

    login('login_prueba', v_clave);
    res('L-02', 'login correcto -> OK y 1 fila', v_est = 'OK' AND v_n = 1, v_est || '/' || v_n);
    login('LOGIN_PRUEBA', v_clave);
    res('L-02b', 'el nombre de usuario no distingue mayusculas', v_est = 'OK', v_est);
    login('login_prueba', 'incorrecta');
    res('L-03', 'clave incorrecta -> CREDENCIALES y 0 filas', v_est = 'CREDENCIALES' AND v_n = 0, v_est || '/' || v_n);
    login('no_existe_xyz', v_clave);
    res('L-04', 'usuario inexistente -> CREDENCIALES', v_est = 'CREDENCIALES', v_est);
    login('cajero1', 'cualquiera');
    res('L-05', 'hash de ejemplo de 03 nunca valida', v_est = 'CREDENCIALES', v_est);

    login('admest_prueba', 'mala'); login('admest_prueba', 'mala'); login('admest_prueba', 'mala'); login('admest_prueba', 'mala');
    login('admest_prueba', 'mala');
    res('L-06', '5 intentos fallidos -> BLOQUEADO', v_est = 'BLOQUEADO', v_est);
    login('admest_prueba', v_clave);
    res('L-07', 'cuenta bloqueada no entra ni con la clave correcta', v_est = 'BLOQUEADO', v_est);
    SELECT COUNT(*) INTO v_n FROM auditoria_general WHERE modulo = 'SESION' AND accion = 'CUENTA_BLOQUEADA';
    res('L-08', 'el bloqueo quedo auditado', v_n >= 1, TO_CHAR(v_n));
    UPDATE usuario_sistema SET estado = 'ACTIVO', intentos_fallidos = 0 WHERE nombre_usuario = 'admest_prueba';

    ------------------------------------------------------------------
    -- S: listar y alcance
    ------------------------------------------------------------------
    lis(1, 'USUARIOS', NULL, v_a, v_n);
    res('S-01', 'admin lista USUARIOS', v_a = 0 AND v_n >= 5, v_a || '/' || v_n);
    lis(2, 'USUARIOS', NULL, v_a, v_n);
    res('S-02', 'cajero NO lista USUARIOS (-20101)', v_a = -20101, TO_CHAR(v_a));
    lis(3, 'VENTAS', NULL, v_a, v_n);
    res('S-03', 'auditor NO lista VENTAS (-20101)', v_a = -20101, TO_CHAR(v_a));
    lis(3, 'AUDITORIA', NULL, v_a, v_n);
    res('S-04', 'auditor lista AUDITORIA', v_a = 0, TO_CHAR(v_a));
    lis(99999, 'COMBUSTIBLES', NULL, v_a, v_n);
    res('S-05', 'usuario inexistente -> -20100', v_a = -20100, TO_CHAR(v_a));
    lis(1, 'XYZ', NULL, v_a, v_n);
    res('S-06', 'conjunto desconocido -> error', v_a IN (-20101, -20103), TO_CHAR(v_a));
    lis(2, 'COMBUSTIBLES', NULL, v_a, v_n);
    res('S-07', 'cualquier rol lee catalogos (5 combustibles)', v_a = 0 AND v_n = 5, v_a || '/' || v_n);
    lis(5, 'PLANTAS', NULL, v_a, v_n);
    res('S-08', 'responsable ve solo su planta (1)', v_a = 0 AND v_n = 1, v_a || '/' || v_n);
    lis(v_adm_est, 'ESTACIONES', NULL, v_a, v_n);
    res('S-09', 'admin de estacion ve solo su estacion (1)', v_a = 0 AND v_n = 1, v_a || '/' || v_n);
    lis(1, 'ESTACIONES', NULL, v_a, v_n);
    res('S-10', 'admin ve todas las estaciones (2)', v_a = 0 AND v_n >= 2, v_a || '/' || v_n);

    todos('S-11', 1, ',USUARIOS,PERSONAS,VEHICULOS,RUAT,ESTACIONES,SURTIDORES,DISPENSADORES,PLANTAS,EMPRESAS,CONDUCTORES,CISTERNAS,'
                  || 'REGLAS_CUPO,REGLAS_PRECIO,REGLAS_BIDON,PRECIOS_DIARIOS,VENTAS,ALERTAS,COMBUSTIBLES,TIPOS_VEHICULO,TIPOS_SERVICIO,');
    todos('S-12', 4, 'ESTACIONES,SURTIDORES,DISPENSADORES,PLANTAS,REGLAS_CUPO,REGLAS_PRECIO,REGLAS_BIDON,PRECIOS_DIARIOS,'
                  || 'VENTAS,ALERTAS,DESPACHOS,EXISTENCIAS_SURTIDOR,EXISTENCIAS_PLANTA,AUDITORIA,AUDITORIA_DETALLE');
    todos('S-13', v_adm_est, 'ESTACIONES,SURTIDORES,DISPENSADORES,EXISTENCIAS_SURTIDOR,VENTAS,ALERTAS');
    todos('S-14', 2, 'ESTACIONES,SURTIDORES,DISPENSADORES,VENTAS');
    todos('S-15', 5, 'PLANTAS,ESTACIONES,SURTIDORES,DISPENSADORES,EXISTENCIAS_SURTIDOR,EXISTENCIAS_PLANTA,EMPRESAS,CONDUCTORES,CISTERNAS,DESPACHOS');
    todos('S-16', 3, 'AUDITORIA,AUDITORIA_DETALLE');

    ------------------------------------------------------------------
    -- G: guardar
    ------------------------------------------------------------------
    guar(1, 'PERSONA', 'CREAR', NULL, '{"CI":"T-2003","NOMBRE":"NUEVA","APELLIDO":"PERSONA"}');
    res('G-01', 'admin crea persona', v_est = 'OK', v_est || ' ' || v_msg);
    guar(1, 'PERSONA', 'CREAR', NULL, '{"CI":"T-2003","NOMBRE":"NUEVA","APELLIDO":"PERSONA"}');
    res('G-02', 'persona duplicada -> ERROR con mensaje claro', v_est = 'ERROR' AND v_msg LIKE '%duplicado%', v_est || ' ' || v_msg);
    guar(2, 'PERSONA', 'CREAR', NULL, '{"CI":"T-2004","NOMBRE":"X","APELLIDO":"Y"}');
    res('G-03', 'cajero NO puede crear personas', v_est = 'ERROR' AND v_msg LIKE '%denegado%', v_est || ' ' || v_msg);
    guar(1, 'USUARIO', 'CREAR', NULL, '{"CI":"T-2003","NOMBRE_USUARIO":"nuevo_cajero","CLAVE":"Prueba2026!","ROL":"CAJERO"}');
    res('G-04', 'cajero sin estacion -> ERROR', v_est = 'ERROR', v_est || ' ' || v_msg);
    guar(1, 'USUARIO', 'CREAR', NULL, '{"CI":"T-2003","NOMBRE_USUARIO":"nuevo_cajero","CLAVE":"corta","ROL":"CAJERO","ID_ESTACION":1}');
    res('G-05', 'clave de menos de 8 caracteres -> ERROR', v_est = 'ERROR', v_est || ' ' || v_msg);
    guar(1, 'USUARIO', 'CREAR', NULL, '{"CI":"T-2003","NOMBRE_USUARIO":"nuevo_cajero","CLAVE":"Prueba2026!","ROL":"CAJERO","ID_ESTACION":1}');
    res('G-06', 'crea usuario cajero con estacion', v_est = 'OK', v_est || ' ' || v_msg);
    login('nuevo_cajero', v_clave);
    res('G-07', 'el usuario creado puede iniciar sesion', v_est = 'OK', v_est);
    guar(1, 'USUARIO', 'CAMBIAR_ESTADO', TO_CHAR(v_adm_est), '{"ESTADO":"INACTIVO"}');
    res('G-08', 'admin inactiva un usuario', v_est = 'OK', v_est || ' ' || v_msg);
    lis(v_adm_est, 'ESTACIONES', NULL, v_a, v_n);
    res('G-09', 'un usuario INACTIVO ya no puede usar la API (-20100)', v_a = -20100, TO_CHAR(v_a));
    UPDATE usuario_sistema SET estado = 'ACTIVO' WHERE id_usuario = v_adm_est;

    guar(1, 'PRECIO_DIARIO', 'CREAR', NULL,
         '{"ID_COMBUSTIBLE":1,"FECHA":"2031-01-01","TIPO_CAMBIO_DOLAR":6.96,"PRECIO_INTERNACIONAL_USD":1.25}');
    res('G-10', 'admin registra precio internacional', v_est = 'OK', v_est || ' ' || v_msg);
    SELECT precio_internacional_bs INTO v_a FROM precio_diario_referencia WHERE id_combustible = 1 AND fecha = DATE '2031-01-01';
    res('G-11', 'la base calcula USD x TC = 8.7', ABS(v_a - 8.7) < 0.0001, TO_CHAR(v_a));

    guar(1, 'REGLA_PRECIO', 'CREAR', NULL,
         '{"ID_COMBUSTIBLE":1,"PRECIO_SUBVENCIONADO":3.80,"FECHA_INICIO":"2031-02-01"}');
    res('G-12', 'crea nueva vigencia de precio', v_est = 'OK', v_est || ' ' || v_msg);
    SELECT COUNT(*) INTO v_n FROM regla_precio WHERE id_combustible = 1 AND fecha_fin IS NULL;
    res('G-13', 'queda exactamente 1 regla de precio abierta', v_n = 1, TO_CHAR(v_n));
    guar(1, 'REGLA_PRECIO', 'CREAR', NULL,
         '{"ID_COMBUSTIBLE":1,"PRECIO_SUBVENCIONADO":3.90,"FECHA_INICIO":"2031-01-15"}');
    res('G-14', 'vigencia anterior a la abierta -> ERROR', v_est = 'ERROR', v_est || ' ' || v_msg);
    SELECT id_regla_precio INTO v_id FROM regla_precio WHERE id_combustible = 1 AND fecha_fin IS NULL;
    guar(1, 'REGLA_PRECIO', 'CERRAR_VIGENCIA', TO_CHAR(v_id), '{"FECHA_FIN":"2031-03-01"}');
    res('G-15', 'cierra la vigencia', v_est = 'OK', v_est || ' ' || v_msg);
    guar(1, 'REGLA_PRECIO', 'CERRAR_VIGENCIA', TO_CHAR(v_id), '{"FECHA_FIN":"2031-03-02"}');
    res('G-16', 'cerrar una regla ya cerrada -> ERROR', v_est = 'ERROR', v_est || ' ' || v_msg);

    guar(v_adm_est, 'SURTIDOR', 'CREAR', NULL, '{"ID_ESTACION":2,"FAMILIA":"GASOLINA","CAPACIDAD_MAXIMA":1000}');
    res('G-17', 'admin de estacion NO crea surtidor en otra estacion', v_est = 'ERROR' AND v_msg LIKE '%propia%', v_est || ' ' || v_msg);
    guar(v_adm_est, 'SURTIDOR', 'CREAR', NULL, '{"ID_ESTACION":1,"FAMILIA":"GASOLINA","CAPACIDAD_MAXIMA":1000}');
    res('G-18', 'admin de estacion crea surtidor en la suya', v_est = 'OK', v_est || ' ' || v_msg);
    guar(5, 'EXISTENCIA_PLANTA', 'CREAR', NULL, '{"ID_PLANTA":1,"ID_COMBUSTIBLE":1,"CANTIDAD_DISPONIBLE":1000}');
    res('G-19', 'responsable registra existencia de su planta', v_est = 'OK', v_est || ' ' || v_msg);
    guar(5, 'EXISTENCIA_PLANTA', 'CREAR', NULL, '{"ID_PLANTA":2,"ID_COMBUSTIBLE":1,"CANTIDAD_DISPONIBLE":1000}');
    res('G-20', 'responsable NO registra existencia de otra planta', v_est = 'ERROR', v_est || ' ' || v_msg);
    guar(1, 'ENTIDAD_INEXISTENTE', 'CREAR', NULL, '{}');
    res('G-21', 'entidad desconocida -> ERROR', v_est = 'ERROR', v_est || ' ' || v_msg);

    ------------------------------------------------------------------
    -- O: operaciones
    ------------------------------------------------------------------
    SELECT COUNT(*) INTO v_m FROM venta;
    PKG_API.cotizar_venta(2, 1, 'Y01', 'YT-01', 30, 1, v_est, v_msg, v_a, v_b, v_cant, c);
    v_n := filas(c);
    res('O-01', 'cotizar: estado OK', v_est = 'OK', v_est || ' ' || v_msg);
    res('O-02', 'cotizar: 30 L aceptados, 1 tramo', v_cant = 30 AND v_n = 1, v_cant || '/' || v_n);
    res('O-03', 'cotizar: cupo asignado 40 y disponible 40', v_b = 40 AND v_a = 40, v_a || '/' || v_b);
    SELECT COUNT(*) INTO v_n FROM venta;
    res('O-04', 'cotizar NO guarda la venta', v_n = v_m, v_m || '->' || v_n);

    PKG_API.registrar_venta(2, 1, 'Y01', 'YT-01', 30, 1, NULL, v_est, v_msg, v_id, v_id2, v_al);
    res('O-05', 'registrar_venta OK', v_est = 'OK' AND v_id IS NOT NULL, v_est || ' ' || v_msg);
    SELECT COUNT(*) INTO v_n FROM venta WHERE id_venta = v_id AND id_usuario = 2;
    res('O-06', 'la venta guarda el ID_USUARIO del cajero', v_n = 1, TO_CHAR(v_n));
    PKG_API.cotizar_venta(2, 1, 'Y01', 'YT-01', 30, 1, v_est, v_msg, v_a, v_b, v_cant, c);
    v_n := filas(c);
    res('O-07', 'tras vender 30, quedan 10 subvencionados (2 tramos)', v_a = 10 AND v_n = 2, v_a || '/' || v_n);

    res('O-08', 'responsable de despacho NO registra ventas (-20101)', cod_proc_venta(5, 1) = -20101);
    res('O-09', 'admin NO registra ventas (-20101)', cod_proc_venta(1, 1) = -20101);
    BEGIN
        PKG_API.registrar_despacho(2, 1, 'CIS-001', 4, 1, 100, NULL, v_est, v_msg, v_id);
        res('O-10', 'cajero NO registra despachos (-20101)', FALSE, 'no hubo error');
    EXCEPTION WHEN OTHERS THEN
        res('O-10', 'cajero NO registra despachos (-20101)', SQLCODE = -20101, TO_CHAR(SQLCODE));
    END;
    BEGIN
        PKG_API.registrar_despacho(5, 2, 'CIS-001', 4, 1, 100, NULL, v_est, v_msg, v_id);
        res('O-11', 'responsable NO despacha desde otra planta (-20102)', FALSE, 'no hubo error');
    EXCEPTION WHEN OTHERS THEN
        res('O-11', 'responsable NO despacha desde otra planta (-20102)', SQLCODE = -20102, TO_CHAR(SQLCODE));
    END;
    -- v3: surtidor de gasolina normal con espacio libre para 100 L (algunos tienen la existencia estimada
    -- cerca o por encima de su capacidad por los datos simulados de la carga masiva).
    SELECT MIN(x.id_surtidor) INTO v_surt
      FROM (SELECT DISTINCT e.id_surtidor, s.capacidad_maxima
              FROM existencia_surtidor e JOIN surtidor s ON s.id_surtidor = e.id_surtidor
             WHERE e.id_combustible = 1) x
     WHERE PKG_OPERACIONES.existencia_estimada(x.id_surtidor, 1, LOCALTIMESTAMP) + 100 <= x.capacidad_maxima;
    PKG_API.registrar_despacho(5, 1, 'CIS-001', v_surt, 1, 100, NULL, v_est, v_msg, v_id);
    res('O-12', 'responsable registra despacho de su planta', v_est = 'OK' AND v_id IS NOT NULL, 'surtidor ' || v_surt || ': ' || v_est || ' ' || v_msg);
    SELECT COUNT(*) INTO v_n FROM despacho WHERE id_despacho = v_id AND id_usuario = 5;
    res('O-13', 'el despacho guarda el ID_USUARIO', v_n = 1, TO_CHAR(v_n));

    PKG_API.consultar_cupo(4, 'YT-01', 'LIQUIDO', c, c2, c3, c4, c5);
    v_a := filas(c); v_b := filas(c2); v_n := filas(c3); v_m := filas(c5);
    res('O-14', 'consultar_cupo por placa: 1 persona, 1 vehiculo, 1 cupo, historial >= 1',
        v_a = 1 AND v_b = 1 AND v_n = 1 AND v_m >= 1, v_a || '/' || v_b || '/' || v_n || '/' || v_m);
    v_a := filas(c4);
    PKG_API.consultar_cupo(4, 'ZZZ-NO-EXISTE', 'LIQUIDO', c, c2, c3, c4, c5);
    v_a := filas(c); v_b := filas(c2);
    res('O-15', 'consultar_cupo sin resultado devuelve cursores vacios', v_a = 0 AND v_b = 0, v_a || '/' || v_b);
    BEGIN
        PKG_API.consultar_cupo(2, 'YT-01', 'LIQUIDO', c, c2, c3, c4, c5);
        res('O-16', 'cajero NO consulta cupo (-20101)', FALSE, 'no hubo error');
    EXCEPTION WHEN OTHERS THEN
        res('O-16', 'cajero NO consulta cupo (-20101)', SQLCODE = -20101, TO_CHAR(SQLCODE));
    END;

    -- Alcance del cajero sobre ventas: solo las suyas
    lis(2, 'VENTAS', NULL, v_a, v_n);
    SELECT COUNT(*) INTO v_m FROM venta WHERE id_usuario = 2;
    res('O-17', 'el cajero ve solo sus ventas', v_a = 0 AND v_n = v_m, v_n || ' vs ' || v_m);

    DBMS_OUTPUT.PUT_LINE('=== RESUMEN: ' || v_ok || ' OK, ' || v_fail || ' FALLAS ===');
    ROLLBACK;
EXCEPTION WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('ERROR NO CONTROLADO: ' || SQLERRM);
    DBMS_OUTPUT.PUT_LINE(DBMS_UTILITY.FORMAT_ERROR_BACKTRACE);
    ROLLBACK;
END;
/
