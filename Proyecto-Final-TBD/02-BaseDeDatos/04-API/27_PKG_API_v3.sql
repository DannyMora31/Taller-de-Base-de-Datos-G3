-- ============================================================================
-- 27_PKG_API_v3.sql (24b_PKG_API_v2 + tipo de surtidor por familia de combustible)
-- CAMBIOS v3 (2026-12-20): listar('SURTIDORES') con TIPO y UNIDAD; guardar SURTIDOR/CREAR exige FAMILIA (GASOLINA|DIESEL|GNV)
-- y CAPACIDAD_MAXIMA y crea las mediciones iniciales en 0; DISPENSADOR/CREAR y EDITAR exigen que el combustible
-- sea de la familia del surtidor (los MIXTO anteriores no se restringen); SURTIDOR/EDITAR no baja de la existencia actual.
-- CAMBIOS v2 (2026-12-19): EDITAR/ELIMINAR de SURTIDOR y DISPENSADOR; ALERTA/CAMBIAR_ESTADO_LOTE;
-- REGLA_BIDON/CAMBIAR_SUBVENCION; listar('VENTAS') con TIPO_VEHICULO y TIPO_SERVICIO NULL en bidon;
-- listar('RUAT') con columna GRUPO. Reemplazo completo (CREATE OR REPLACE): conserva los permisos.
-- Paquete PKG_API: es la UNICA puerta de entrada de la aplicacion (interfaz web).
-- La aplicacion se conecta como USR_APP (rol ROL_APP) y solo puede EJECUTAR este
-- paquete; no lee ni escribe las tablas directamente.
--
-- Ejecutar DESPUES de 01, 03 y 04 (necesita tablas, datos y PKG_OPERACIONES),
-- conectado como COMB (el dueno del esquema). F5 (Run Script) en SQL Developer.
-- Si hay errores de compilacion: SHOW ERRORS PACKAGE BODY PKG_API
--
-- NOTA IMPORTANTE: este codigo fue escrito y revisado a mano, pero NO se pudo
-- compilar ni ejecutar en Oracle al momento de generarlo. Hay que compilarlo y
-- correr 13_Pruebas_PKG_API.sql; anotar el resultado real.
--
-- QUE HACE
--   1. Valida el rol del usuario y su alcance (su estacion o su planta) en la
--      base de datos. La aplicacion solo envia el ID del usuario de la sesion.
--   2. Consultas (listar): devuelven un SYS_REFCURSOR con las columnas que
--      muestra la interfaz. Nunca devuelven CLAVE_HASH ni HUELLA_DIGITAL.
--   3. Altas y cambios (guardar): validan, escriben y auditan.
--   4. Operaciones de negocio: cotizar_venta (sin guardar), registrar_venta,
--      registrar_despacho (llaman a PKG_OPERACIONES) y consultar_cupo.
--
-- TRANSACCIONES
--   Estos procedimientos NO hacen COMMIT. Quien llama (la aplicacion) hace
--   COMMIT si el resultado es OK. En guardar, un error devuelve p_estado='ERROR'
--   y deshace solo lo que hizo ese procedimiento.
--
-- LIMITACION CONOCIDA
--   La aplicacion confia en el ID_USUARIO de su sesion: quien controle esa
--   sesion podria llamar al paquete con otro ID. Para produccion habria que
--   firmar la sesion o abrir una conexion Oracle por usuario.
--
-- CODIGOS DE ERROR (ORA-20xxx)
--   -20100 sesion no iniciada o usuario no activo   -20101 acceso denegado por rol
--   -20102 fuera de su estacion o planta           -20103 conjunto o entidad desconocido
--   -20110 registro inexistente    -20111 estado invalido      -20112 dato obligatorio
--   -20113 accion no permitida     -20120 duplicado            -20121 referencia inexistente
--   -20122 valor invalido          -20123 contrasena corta     -20124 rol invalido
--   -20125 asignacion invalida     -20130 vigencia solapada    -20131 regla ya cerrada
-- ============================================================================

CREATE OR REPLACE PACKAGE PKG_API AS

    -- Devuelve 'SHA256:<sal>:<hash>' para guardar en USUARIO_SISTEMA.CLAVE_HASH.
    FUNCTION generar_hash (p_clave IN VARCHAR2) RETURN VARCHAR2;

    -- p_estado: OK | CREDENCIALES | BLOQUEADO | INACTIVO. Al quinto intento fallido se bloquea la cuenta.
    PROCEDURE iniciar_sesion (
        p_usuario  IN  VARCHAR2,
        p_clave    IN  VARCHAR2,
        p_ip       IN  VARCHAR2,
        p_estado   OUT VARCHAR2,
        p_mensaje  OUT VARCHAR2,
        p_cursor   OUT SYS_REFCURSOR
    );

    -- p_filtros es un JSON, por ejemplo {"desde":"2026-12-01","hasta":"2026-12-15"}.
    PROCEDURE listar (
        p_id_usuario IN  NUMBER,
        p_conjunto   IN  VARCHAR2,
        p_filtros    IN  VARCHAR2,
        p_cursor     OUT SYS_REFCURSOR
    );

    -- p_accion: CREAR | ACTUALIZAR (solo PERSONA y USUARIO) | CAMBIAR_ESTADO | CERRAR_VIGENCIA (solo reglas)
    --           v2: EDITAR y ELIMINAR (SURTIDOR, DISPENSADOR) | CAMBIAR_ESTADO_LOTE (ALERTA) | CAMBIAR_SUBVENCION (REGLA_BIDON)
    -- p_clave: clave del registro (CI, placa o ID). p_datos: JSON con los campos.
    PROCEDURE guardar (
        p_id_usuario IN  NUMBER,
        p_entidad    IN  VARCHAR2,
        p_accion     IN  VARCHAR2,
        p_clave      IN  VARCHAR2,
        p_datos      IN  VARCHAR2,
        p_estado     OUT VARCHAR2,
        p_mensaje    OUT VARCHAR2
    );

    -- Vista previa de una venta: ejecuta registrar_venta y la deshace (no guarda nada).
    PROCEDURE cotizar_venta (
        p_id_usuario     IN  NUMBER,
        p_id_dispensador IN  NUMBER,
        p_ci             IN  VARCHAR2,
        p_placa          IN  VARCHAR2,
        p_cantidad       IN  NUMBER,
        p_huella_ok      IN  NUMBER,
        p_estado         OUT VARCHAR2,
        p_mensaje        OUT VARCHAR2,
        p_cupo_disponible OUT NUMBER,
        p_cupo_asignado  OUT NUMBER,
        p_cant_aceptada  OUT NUMBER,
        p_tramos         OUT SYS_REFCURSOR
    );

    PROCEDURE registrar_venta (
        p_id_usuario     IN  NUMBER,
        p_id_dispensador IN  NUMBER,
        p_ci             IN  VARCHAR2,
        p_placa          IN  VARCHAR2,     -- NULL = bidon
        p_cantidad       IN  NUMBER,
        p_huella_ok      IN  NUMBER,
        p_fecha          IN  TIMESTAMP,    -- NULL = ahora
        p_estado         OUT VARCHAR2,
        p_mensaje        OUT VARCHAR2,
        p_id_venta_1     OUT NUMBER,
        p_id_venta_2     OUT NUMBER,
        p_alertas        OUT VARCHAR2      -- tipos de alerta generados, separados por coma
    );

    PROCEDURE registrar_despacho (
        p_id_usuario     IN  NUMBER,
        p_id_planta      IN  NUMBER,
        p_placa_cisterna IN  VARCHAR2,     -- NULL = gasoducto (solo GAS)
        p_id_surtidor    IN  NUMBER,
        p_id_combustible IN  NUMBER,
        p_cantidad       IN  NUMBER,
        p_fecha          IN  TIMESTAMP,    -- NULL = ahora
        p_estado         OUT VARCHAR2,
        p_mensaje        OUT VARCHAR2,
        p_id_despacho    OUT NUMBER
    );

    -- p_termino: CI, placa o parte del nombre. p_grupo: LIQUIDO | GAS.
    PROCEDURE consultar_cupo (
        p_id_usuario IN  NUMBER,
        p_termino    IN  VARCHAR2,
        p_grupo      IN  VARCHAR2,
        p_persona    OUT SYS_REFCURSOR,
        p_vehiculos  OUT SYS_REFCURSOR,
        p_cupo       OUT SYS_REFCURSOR,
        p_bidon      OUT SYS_REFCURSOR,
        p_historial  OUT SYS_REFCURSOR
    );

END PKG_API;
/

CREATE OR REPLACE PACKAGE BODY PKG_API AS

    c_max_intentos CONSTANT NUMBER := 5;
    -- Catalogos: los puede leer cualquier rol
    c_catalogos    CONSTANT VARCHAR2(100) := ',COMBUSTIBLES,TIPOS_VEHICULO,TIPOS_SERVICIO,';

    ----------------------------------------------------------------------
    -- Tipos
    ----------------------------------------------------------------------
    TYPE t_ses IS RECORD (
        id           NUMBER,
        ci           VARCHAR2(25),
        rol          VARCHAR2(20),
        id_estacion  NUMBER,
        id_planta    NUMBER
    );

    -- Datos de entrada de guardar (se leen del JSON)
    TYPE t_d IS RECORD (
        ci VARCHAR2(25), nombre VARCHAR2(150), apellido VARCHAR2(100), telefono VARCHAR2(30),
        correo VARCHAR2(150), direccion VARCHAR2(250),
        placa VARCHAR2(20), id_tipo_vehiculo NUMBER, marca VARCHAR2(80), modelo VARCHAR2(80),
        anio NUMBER, color VARCHAR2(40), capacidad_tanque NUMBER, id_tipo_servicio NUMBER,
        ci_propietario VARCHAR2(25), id_combustible NUMBER, cilindrada NUMBER,
        nombre_usuario VARCHAR2(30), clave VARCHAR2(200), rol VARCHAR2(20),
        id_estacion NUMBER, id_planta NUMBER,
        ciudad VARCHAR2(100), departamento VARCHAR2(100), latitud NUMBER, longitud NUMBER,
        id_surtidor NUMBER, capacidad_maxima NUMBER, numero_manguera VARCHAR2(30),
        ubicacion VARCHAR2(250), nit VARCHAR2(30), licencia VARCHAR2(50),
        placa_cisterna VARCHAR2(20), id_empresa NUMBER, id_conductor NUMBER,
        capacidad_combustible NUMBER, unidad_medida VARCHAR2(20),
        periodo_dias NUMBER, cantidad_maxima NUMBER, grupo VARCHAR2(20),
        fecha_inicio DATE, fecha_fin DATE, precio_subvencionado NUMBER,
        cantidad_tope NUMBER, cantidad_subvencionada NUMBER, estado_subvencion VARCHAR2(10),
        fecha DATE, tipo_cambio NUMBER, precio_usd NUMBER, cantidad_disponible NUMBER,
        estado VARCHAR2(20), nombre_regla VARCHAR2(120), descripcion VARCHAR2(300),
        familia VARCHAR2(20)
    );

    ----------------------------------------------------------------------
    -- Claves (hash con sal)
    ----------------------------------------------------------------------
    FUNCTION hash_con_sal (p_sal VARCHAR2, p_clave VARCHAR2) RETURN VARCHAR2 IS
        v_hash VARCHAR2(64);
    BEGIN
        SELECT RAWTOHEX(STANDARD_HASH(p_sal || p_clave, 'SHA256')) INTO v_hash FROM dual;
        RETURN v_hash;
    END hash_con_sal;

    FUNCTION generar_hash (p_clave IN VARCHAR2) RETURN VARCHAR2 IS
        v_sal VARCHAR2(64);
    BEGIN
        SELECT RAWTOHEX(SYS_GUID()) || RAWTOHEX(SYS_GUID()) INTO v_sal FROM dual;
        RETURN 'SHA256:' || v_sal || ':' || hash_con_sal(v_sal, p_clave);
    END generar_hash;

    FUNCTION verificar_hash (p_clave VARCHAR2, p_guardado VARCHAR2) RETURN BOOLEAN IS
        v_sal  VARCHAR2(100);
        v_hash VARCHAR2(100);
    BEGIN
        IF p_guardado IS NULL OR p_guardado NOT LIKE 'SHA256:%:%' THEN
            RETURN FALSE;
        END IF;
        v_sal  := REGEXP_SUBSTR(p_guardado, '[^:]+', 1, 2);
        v_hash := REGEXP_SUBSTR(p_guardado, '[^:]+', 1, 3);
        RETURN hash_con_sal(v_sal, p_clave) = UPPER(v_hash);
    END verificar_hash;

    ----------------------------------------------------------------------
    -- Auditoria y mensajes
    ----------------------------------------------------------------------
    PROCEDURE aud (p_ci VARCHAR2, p_accion VARCHAR2, p_modulo VARCHAR2, p_id VARCHAR2,
                   p_nuevos VARCHAR2 DEFAULT NULL, p_ant VARCHAR2 DEFAULT NULL,
                   p_id_regla NUMBER DEFAULT NULL) IS
        v_id NUMBER;
    BEGIN
        INSERT INTO auditoria_general (ci, accion, id_registro_afectado, ip_origen, modulo)
        VALUES (p_ci, p_accion, SUBSTR(p_id, 1, 60),
                SUBSTR(SYS_CONTEXT('USERENV', 'IP_ADDRESS'), 1, 45), p_modulo)
        RETURNING id_auditoria INTO v_id;
        IF p_id_regla IS NOT NULL THEN
            INSERT INTO auditoria_regla (id_regla, datos_nuevos, datos_anteriores, id_auditoria)
            VALUES (p_id_regla, p_nuevos, p_ant, v_id);
        END IF;
    END aud;

    FUNCTION limpiar_error (p_code NUMBER, p_msg VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        IF p_code = -1 THEN
            RETURN 'Ya existe un registro con esos datos (valor duplicado).';
        ELSIF p_code = -2291 THEN
            RETURN 'Hace referencia a un dato que no existe.';
        ELSIF p_code = -2292 THEN
            RETURN 'No se puede eliminar o cambiar: tiene registros relacionados.';
        ELSIF p_code = -2290 THEN
            RETURN 'Algun valor no esta permitido por las reglas de la base de datos.';
        ELSIF p_code = -1400 THEN
            RETURN 'Falta un dato obligatorio.';
        ELSIF p_code BETWEEN -20999 AND -20000 THEN
            RETURN SUBSTR(REGEXP_REPLACE(p_msg, '^ORA-[0-9]+: ', ''), 1, 400);
        END IF;
        RETURN 'Error de base de datos (' || p_code || ').';
    END limpiar_error;

    PROCEDURE oblig (p_campos VARCHAR2) IS
    BEGIN
        RAISE_APPLICATION_ERROR(-20112, 'Dato obligatorio: ' || p_campos || '.');
    END oblig;

    ----------------------------------------------------------------------
    -- Sesion, roles y alcance
    ----------------------------------------------------------------------
    FUNCTION sesion (p_id NUMBER) RETURN t_ses IS
        s        t_ses;
        v_estado VARCHAR2(20);
    BEGIN
        IF p_id IS NULL THEN
            RAISE_APPLICATION_ERROR(-20100, 'Sesion no iniciada.');
        END IF;
        BEGIN
            SELECT id_usuario, ci, rol, id_estacion, id_planta, estado
              INTO s.id, s.ci, s.rol, s.id_estacion, s.id_planta, v_estado
              FROM usuario_sistema
             WHERE id_usuario = p_id;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20100, 'Sesion no valida.');
        END;
        IF v_estado <> 'ACTIVO' THEN
            RAISE_APPLICATION_ERROR(-20100, 'El usuario no esta activo.');
        END IF;
        RETURN s;
    END sesion;

    FUNCTION lista_lectura (p_rol VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        RETURN c_catalogos || CASE p_rol
            WHEN 'ADMIN_SISTEMA' THEN
                ',USUARIOS,PERSONAS,VEHICULOS,RUAT,ESTACIONES,SURTIDORES,DISPENSADORES,PLANTAS,EMPRESAS,CONDUCTORES,CISTERNAS,'
                || 'REGLAS_CUPO,REGLAS_PRECIO,REGLAS_BIDON,PRECIOS_DIARIOS,VENTAS,ALERTAS,'
            WHEN 'SUPERVISOR_ANH' THEN
                ',ESTACIONES,SURTIDORES,DISPENSADORES,PLANTAS,REGLAS_CUPO,REGLAS_PRECIO,REGLAS_BIDON,PRECIOS_DIARIOS,'
                || 'VENTAS,ALERTAS,DESPACHOS,EXISTENCIAS_SURTIDOR,EXISTENCIAS_PLANTA,AUDITORIA,AUDITORIA_DETALLE,'
            WHEN 'ADMIN_ESTACION' THEN
                ',ESTACIONES,SURTIDORES,DISPENSADORES,EXISTENCIAS_SURTIDOR,VENTAS,ALERTAS,'
            WHEN 'CAJERO' THEN
                ',ESTACIONES,SURTIDORES,DISPENSADORES,VENTAS,'
            WHEN 'RESP_DESPACHO' THEN
                ',PLANTAS,ESTACIONES,SURTIDORES,DISPENSADORES,EXISTENCIAS_SURTIDOR,EXISTENCIAS_PLANTA,EMPRESAS,CONDUCTORES,CISTERNAS,DESPACHOS,'
            WHEN 'AUDITOR' THEN
                ',AUDITORIA,AUDITORIA_DETALLE,'
            ELSE ','
        END;
    END lista_lectura;

    FUNCTION lista_escritura (p_rol VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        RETURN CASE p_rol
            WHEN 'ADMIN_SISTEMA' THEN
                ',PERSONA,VEHICULO,RUAT,USUARIO,ESTACION,SURTIDOR,DISPENSADOR,PLANTA,EMPRESA,CONDUCTOR,CISTERNA,'
                || 'REGLA_CUPO,REGLA_PRECIO,REGLA_BIDON,PRECIO_DIARIO,'
            WHEN 'SUPERVISOR_ANH' THEN ',ALERTA,'
            WHEN 'ADMIN_ESTACION' THEN ',SURTIDOR,DISPENSADOR,EXISTENCIA_SURTIDOR,'
            WHEN 'RESP_DESPACHO'  THEN ',EXISTENCIA_PLANTA,'
            ELSE ','
        END;
    END lista_escritura;

    FUNCTION lista_operaciones (p_rol VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        RETURN CASE p_rol
            WHEN 'CAJERO'         THEN ',REGISTRAR_VENTA,COTIZAR_VENTA,'
            WHEN 'RESP_DESPACHO'  THEN ',REGISTRAR_DESPACHO,'
            WHEN 'SUPERVISOR_ANH' THEN ',CONSULTAR_CUPO,'
            WHEN 'ADMIN_ESTACION' THEN ',CONSULTAR_CUPO,'
            ELSE ','
        END;
    END lista_operaciones;

    PROCEDURE exigir (p_lista VARCHAR2, p_item VARCHAR2, p_rol VARCHAR2, p_que VARCHAR2) IS
    BEGIN
        IF INSTR(p_lista, ',' || p_item || ',') = 0 THEN
            RAISE_APPLICATION_ERROR(-20101,
                'Acceso denegado: el rol ' || p_rol || ' no puede ' || p_que || ' ' || p_item || '.');
        END IF;
    END exigir;

    PROCEDURE exigir_estacion (s t_ses, p_id_estacion NUMBER) IS
    BEGIN
        IF s.rol = 'ADMIN_ESTACION' AND (p_id_estacion IS NULL OR p_id_estacion <> s.id_estacion) THEN
            RAISE_APPLICATION_ERROR(-20102, 'Solo puede operar sobre su propia estacion.');
        END IF;
    END exigir_estacion;

    FUNCTION estacion_de_surtidor (p_id_surtidor NUMBER) RETURN NUMBER IS
        v_est NUMBER;
    BEGIN
        SELECT id_estacion INTO v_est FROM surtidor WHERE id_surtidor = p_id_surtidor;
        RETURN v_est;
    EXCEPTION WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20121, 'El surtidor no existe.');
    END estacion_de_surtidor;

    ----------------------------------------------------------------------
    -- Lectura del JSON de guardar
    ----------------------------------------------------------------------
    FUNCTION leer_datos (p_json VARCHAR2) RETURN t_d IS
        d t_d;
    BEGIN
        IF p_json IS NULL THEN
            RETURN d;
        END IF;
        SELECT JSON_VALUE(p_json, '$.CI'), JSON_VALUE(p_json, '$.NOMBRE'), JSON_VALUE(p_json, '$.APELLIDO'),
               JSON_VALUE(p_json, '$.TELEFONO'), JSON_VALUE(p_json, '$.CORREO'), JSON_VALUE(p_json, '$.DIRECCION'),
               JSON_VALUE(p_json, '$.PLACA_VEHICULO'), JSON_VALUE(p_json, '$.ID_TIPO_VEHICULO' RETURNING NUMBER),
               JSON_VALUE(p_json, '$.MARCA'), JSON_VALUE(p_json, '$.MODELO'),
               JSON_VALUE(p_json, '$.ANIO' RETURNING NUMBER), JSON_VALUE(p_json, '$.COLOR'),
               JSON_VALUE(p_json, '$.CAPACIDAD_TANQUE' RETURNING NUMBER), JSON_VALUE(p_json, '$.ID_TIPO_SERVICIO' RETURNING NUMBER),
               JSON_VALUE(p_json, '$.CI_PROPIETARIO'), JSON_VALUE(p_json, '$.ID_COMBUSTIBLE' RETURNING NUMBER),
               JSON_VALUE(p_json, '$.CILINDRADA' RETURNING NUMBER),
               JSON_VALUE(p_json, '$.NOMBRE_USUARIO'), JSON_VALUE(p_json, '$.CLAVE'), JSON_VALUE(p_json, '$.ROL'),
               JSON_VALUE(p_json, '$.ID_ESTACION' RETURNING NUMBER), JSON_VALUE(p_json, '$.ID_PLANTA' RETURNING NUMBER),
               JSON_VALUE(p_json, '$.CIUDAD'), JSON_VALUE(p_json, '$.DEPARTAMENTO'),
               JSON_VALUE(p_json, '$.LATITUD' RETURNING NUMBER), JSON_VALUE(p_json, '$.LONGITUD' RETURNING NUMBER),
               JSON_VALUE(p_json, '$.ID_SURTIDOR' RETURNING NUMBER), JSON_VALUE(p_json, '$.CAPACIDAD_MAXIMA' RETURNING NUMBER),
               JSON_VALUE(p_json, '$.NUMERO_MANGUERA'),
               JSON_VALUE(p_json, '$.UBICACION'), JSON_VALUE(p_json, '$.NIT'), JSON_VALUE(p_json, '$.LICENCIA'),
               JSON_VALUE(p_json, '$.PLACA_CISTERNA'), JSON_VALUE(p_json, '$.ID_EMPRESA' RETURNING NUMBER),
               JSON_VALUE(p_json, '$.ID_CONDUCTOR' RETURNING NUMBER),
               JSON_VALUE(p_json, '$.CAPACIDAD_COMBUSTIBLE' RETURNING NUMBER), JSON_VALUE(p_json, '$.UNIDAD_MEDIDA'),
               JSON_VALUE(p_json, '$.PERIODO_DIAS' RETURNING NUMBER), JSON_VALUE(p_json, '$.CANTIDAD_MAXIMA' RETURNING NUMBER),
               JSON_VALUE(p_json, '$.GRUPO'),
               JSON_VALUE(p_json, '$.FECHA_INICIO' RETURNING DATE), JSON_VALUE(p_json, '$.FECHA_FIN' RETURNING DATE),
               JSON_VALUE(p_json, '$.PRECIO_SUBVENCIONADO' RETURNING NUMBER),
               JSON_VALUE(p_json, '$.CANTIDAD_TOPE' RETURNING NUMBER), JSON_VALUE(p_json, '$.CANTIDAD_SUBVENCIONADA' RETURNING NUMBER),
               JSON_VALUE(p_json, '$.ESTADO_SUBVENCION'),
               JSON_VALUE(p_json, '$.FECHA' RETURNING DATE), JSON_VALUE(p_json, '$.TIPO_CAMBIO_DOLAR' RETURNING NUMBER),
               JSON_VALUE(p_json, '$.PRECIO_INTERNACIONAL_USD' RETURNING NUMBER), JSON_VALUE(p_json, '$.CANTIDAD_DISPONIBLE' RETURNING NUMBER),
               JSON_VALUE(p_json, '$.ESTADO'), JSON_VALUE(p_json, '$.NOMBRE_REGLA'), JSON_VALUE(p_json, '$.DESCRIPCION'),
               UPPER(JSON_VALUE(p_json, '$.FAMILIA'))
          INTO d.ci, d.nombre, d.apellido,
               d.telefono, d.correo, d.direccion,
               d.placa, d.id_tipo_vehiculo,
               d.marca, d.modelo,
               d.anio, d.color,
               d.capacidad_tanque, d.id_tipo_servicio,
               d.ci_propietario, d.id_combustible,
               d.cilindrada,
               d.nombre_usuario, d.clave, d.rol,
               d.id_estacion, d.id_planta,
               d.ciudad, d.departamento,
               d.latitud, d.longitud,
               d.id_surtidor, d.capacidad_maxima,
               d.numero_manguera,
               d.ubicacion, d.nit, d.licencia,
               d.placa_cisterna, d.id_empresa,
               d.id_conductor,
               d.capacidad_combustible, d.unidad_medida,
               d.periodo_dias, d.cantidad_maxima,
               d.grupo,
               d.fecha_inicio, d.fecha_fin,
               d.precio_subvencionado,
               d.cantidad_tope, d.cantidad_subvencionada,
               d.estado_subvencion,
               d.fecha, d.tipo_cambio,
               d.precio_usd, d.cantidad_disponible,
               d.estado, d.nombre_regla, d.descripcion,
               d.familia
          FROM dual;
        RETURN d;
    END leer_datos;

    ----------------------------------------------------------------------
    -- INICIAR SESION
    ----------------------------------------------------------------------
    PROCEDURE iniciar_sesion (
        p_usuario  IN  VARCHAR2,
        p_clave    IN  VARCHAR2,
        p_ip       IN  VARCHAR2,
        p_estado   OUT VARCHAR2,
        p_mensaje  OUT VARCHAR2,
        p_cursor   OUT SYS_REFCURSOR
    ) IS
        v_id     NUMBER;
        v_ci     VARCHAR2(25);
        v_hash   VARCHAR2(255);
        v_est    VARCHAR2(20);
        v_int    NUMBER;
        c_generico CONSTANT VARCHAR2(60) := 'Usuario o contrasena incorrectos.';
    BEGIN
        p_estado  := 'CREDENCIALES';
        p_mensaje := c_generico;
        OPEN p_cursor FOR SELECT CAST(NULL AS NUMBER) AS id_usuario FROM dual WHERE 1 = 0;

        BEGIN
            SELECT id_usuario, ci, clave_hash, estado, intentos_fallidos
              INTO v_id, v_ci, v_hash, v_est, v_int
              FROM usuario_sistema
             WHERE LOWER(nombre_usuario) = LOWER(TRIM(p_usuario))
               FOR UPDATE;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            aud(NULL, 'LOGIN_FALLIDO', 'SESION', 'USUARIO=' || SUBSTR(TRIM(p_usuario), 1, 40));
            RETURN;
        END;

        IF v_est = 'BLOQUEADO' THEN
            p_estado  := 'BLOQUEADO';
            p_mensaje := 'Cuenta bloqueada por intentos fallidos. Contacte al administrador.';
            RETURN;
        ELSIF v_est <> 'ACTIVO' THEN
            p_estado  := 'INACTIVO';
            p_mensaje := 'Cuenta inactiva. Contacte al administrador.';
            RETURN;
        END IF;

        IF NOT verificar_hash(p_clave, v_hash) THEN
            v_int := v_int + 1;
            IF v_int >= c_max_intentos THEN
                UPDATE usuario_sistema SET intentos_fallidos = v_int, estado = 'BLOQUEADO' WHERE id_usuario = v_id;
                aud(v_ci, 'CUENTA_BLOQUEADA', 'SESION', TO_CHAR(v_id));
                p_estado  := 'BLOQUEADO';
                p_mensaje := 'Cuenta bloqueada por intentos fallidos. Contacte al administrador.';
            ELSE
                UPDATE usuario_sistema SET intentos_fallidos = v_int WHERE id_usuario = v_id;
                aud(v_ci, 'LOGIN_FALLIDO', 'SESION', TO_CHAR(v_id));
            END IF;
            RETURN;
        END IF;

        UPDATE usuario_sistema
           SET intentos_fallidos = 0, fecha_ultimo_acceso = LOCALTIMESTAMP
         WHERE id_usuario = v_id;
        aud(v_ci, 'LOGIN_OK', 'SESION', TO_CHAR(v_id));
        p_estado  := 'OK';
        p_mensaje := 'Sesion iniciada.';
        OPEN p_cursor FOR
            SELECT us.id_usuario, us.ci, us.nombre_usuario,
                   pe.nombre || ' ' || pe.apellido AS nombre_completo,
                   us.rol, us.id_estacion, us.id_planta, us.estado
              FROM usuario_sistema us
              JOIN persona pe ON pe.ci = us.ci
             WHERE us.id_usuario = v_id;
    END iniciar_sesion;

    ----------------------------------------------------------------------
    -- LISTAR
    ----------------------------------------------------------------------
    PROCEDURE listar (
        p_id_usuario IN  NUMBER,
        p_conjunto   IN  VARCHAR2,
        p_filtros    IN  VARCHAR2,
        p_cursor     OUT SYS_REFCURSOR
    ) IS
        ses       t_ses;
        v_conj    VARCHAR2(40) := UPPER(TRIM(p_conjunto));
        v_est     NUMBER;           -- alcance por estacion (NULL = sin limite)
        v_pl      NUMBER;           -- alcance por planta
        v_uid     NUMBER;           -- alcance "solo lo mio"
        v_mask    NUMBER := 0;      -- 1 = enmascarar CI
        v_desde   DATE;
        v_hasta   DATE;
        v_id_aud  NUMBER;
        v_modulo  VARCHAR2(30);
    BEGIN
        ses := sesion(p_id_usuario);
        exigir(lista_lectura(ses.rol), v_conj, ses.rol, 'consultar');

        IF ses.rol IN ('ADMIN_ESTACION', 'CAJERO') THEN v_est := ses.id_estacion; END IF;
        IF ses.rol = 'RESP_DESPACHO' THEN v_pl := ses.id_planta; END IF;
        IF ses.rol IN ('CAJERO', 'RESP_DESPACHO') THEN v_uid := ses.id; END IF;
        IF ses.rol = 'ADMIN_ESTACION' THEN v_mask := 1; END IF;

        IF p_filtros IS NOT NULL THEN
            SELECT JSON_VALUE(p_filtros, '$.desde' RETURNING DATE),
                   JSON_VALUE(p_filtros, '$.hasta' RETURNING DATE),
                   JSON_VALUE(p_filtros, '$.id_auditoria' RETURNING NUMBER),
                   JSON_VALUE(p_filtros, '$.modulo')
              INTO v_desde, v_hasta, v_id_aud, v_modulo
              FROM dual;
        END IF;

        -- ---------------- catalogos ----------------
        IF v_conj = 'COMBUSTIBLES' THEN
            OPEN p_cursor FOR
                SELECT id_combustible, tipo AS nombre, grupo, familia,
                       CASE grupo WHEN 'GAS' THEN 'm3' ELSE 'L' END AS unidad, estado
                  FROM combustible ORDER BY id_combustible;

        ELSIF v_conj = 'TIPOS_VEHICULO' THEN
            OPEN p_cursor FOR
                SELECT id_tipo_vehiculo, nombre, descripcion FROM tipo_vehiculo ORDER BY id_tipo_vehiculo;

        ELSIF v_conj = 'TIPOS_SERVICIO' THEN
            OPEN p_cursor FOR
                SELECT id_tipo_servicio, nombre, tipo FROM tipo_servicio ORDER BY id_tipo_servicio;

        -- ---------------- infraestructura ----------------
        ELSIF v_conj = 'ESTACIONES' THEN
            OPEN p_cursor FOR
                SELECT id_estacion, nombre, direccion, ciudad, departamento, latitud, longitud, estado
                  FROM estacion_servicio
                 WHERE (v_est IS NULL OR id_estacion = v_est)
                 ORDER BY id_estacion;

        ELSIF v_conj = 'SURTIDORES' THEN
            OPEN p_cursor FOR
                SELECT t.id_surtidor, t.codigo, t.id_estacion, t.estacion, t.departamento, t.capacidad_maxima, t.estado,
                       t.tipo, CASE WHEN t.tipo = 'GNV' THEN 'm3' ELSE 'L' END AS unidad
                  FROM (SELECT s.id_surtidor, 'SRT-' || LPAD(s.id_surtidor, 3, '0') AS codigo,
                               s.id_estacion, e.nombre AS estacion, e.departamento, s.capacidad_maxima, s.estado,
                               -- v3: el TIPO del surtidor sale de la familia de sus combustibles
                               -- (existencia_surtidor y dispensador): una familia = ese tipo; varias = MIXTO; ninguna = NULL
                               (SELECT CASE COUNT(DISTINCT c.familia) WHEN 0 THEN NULL WHEN 1 THEN MIN(c.familia) ELSE 'MIXTO' END
                                  FROM (SELECT id_combustible FROM existencia_surtidor WHERE id_surtidor = s.id_surtidor
                                        UNION
                                        SELECT id_combustible FROM dispensador WHERE id_surtidor = s.id_surtidor) x
                                  JOIN combustible c ON c.id_combustible = x.id_combustible) AS tipo
                          FROM surtidor s
                          JOIN estacion_servicio e ON e.id_estacion = s.id_estacion
                         WHERE (v_est IS NULL OR s.id_estacion = v_est)) t
                 ORDER BY t.id_surtidor;

        ELSIF v_conj = 'DISPENSADORES' THEN
            OPEN p_cursor FOR
                SELECT di.id_dispensador, di.id_surtidor,
                       'SRT-' || LPAD(di.id_surtidor, 3, '0') AS surtidor,
                       s.id_estacion, e.nombre AS estacion,
                       di.id_combustible, c.tipo AS combustible, c.grupo,
                       CASE c.grupo WHEN 'GAS' THEN 'm3' ELSE 'L' END AS unidad,
                       di.numero_manguera,
                       'SRT-' || LPAD(di.id_surtidor, 3, '0') || ' - ' || di.numero_manguera || ' - ' || c.tipo AS dispensador_label,
                       di.estado
                  FROM dispensador di
                  JOIN surtidor s          ON s.id_surtidor    = di.id_surtidor
                  JOIN estacion_servicio e ON e.id_estacion    = s.id_estacion
                  JOIN combustible c       ON c.id_combustible = di.id_combustible
                 WHERE (v_est IS NULL OR s.id_estacion = v_est)
                 ORDER BY di.id_dispensador;

        ELSIF v_conj = 'PLANTAS' THEN
            OPEN p_cursor FOR
                SELECT id_planta, nombre, ubicacion, capacidad_maxima
                  FROM planta_almacenamiento
                 WHERE (v_pl IS NULL OR id_planta = v_pl)
                 ORDER BY id_planta;

        ELSIF v_conj = 'EMPRESAS' THEN
            OPEN p_cursor FOR
                SELECT id_empresa, nombre, nit, telefono, direccion, estado FROM empresa_transporte ORDER BY id_empresa;

        ELSIF v_conj = 'CONDUCTORES' THEN
            OPEN p_cursor FOR
                SELECT co.id_conductor, co.licencia, co.ci, pe.nombre || ' ' || pe.apellido AS nombre, co.estado
                  FROM conductor co JOIN persona pe ON pe.ci = co.ci
                 ORDER BY co.id_conductor;

        ELSIF v_conj = 'CISTERNAS' THEN
            OPEN p_cursor FOR
                SELECT ci_.placa_cisterna, ci_.id_empresa, em.nombre AS empresa, ci_.id_conductor,
                       pe.nombre || ' ' || pe.apellido AS conductor, co.licencia,
                       ci_.capacidad_combustible, ci_.unidad_medida, ci_.estado
                  FROM cisterna ci_
                  JOIN empresa_transporte em ON em.id_empresa = ci_.id_empresa
                  JOIN conductor co          ON co.id_conductor = ci_.id_conductor
                  JOIN persona pe            ON pe.ci = co.ci
                 ORDER BY ci_.placa_cisterna;

        -- ---------------- personas y vehiculos ----------------
        ELSIF v_conj = 'PERSONAS' THEN
            OPEN p_cursor FOR
                SELECT * FROM (
                    SELECT ci, nombre, apellido, telefono, correo, direccion, estado,
                           CASE WHEN huella_digital IS NULL THEN 0 ELSE 1 END AS tiene_huella
                      FROM persona ORDER BY ci)
                 WHERE ROWNUM <= 20000;

        ELSIF v_conj = 'RUAT' THEN
            OPEN p_cursor FOR
                SELECT * FROM (
                    SELECT r.id_ruat, r.placa_vehiculo, r.marca, r.modelo, r.anio, r.color, r.capacidad_tanque,
                           r.cilindrada, r.id_tipo_servicio, ts.nombre AS tipo_servicio,
                           r.id_combustible, c.tipo AS combustible,
                           r.ci_propietario, pe.nombre || ' ' || pe.apellido AS propietario,
                           r.fecha_registro, r.estado_registro, c.grupo AS grupo
                      FROM ruat r
                      JOIN tipo_servicio ts ON ts.id_tipo_servicio = r.id_tipo_servicio
                      JOIN combustible c    ON c.id_combustible   = r.id_combustible
                      JOIN persona pe       ON pe.ci              = r.ci_propietario
                     ORDER BY r.id_ruat)
                 WHERE ROWNUM <= 20000;

        ELSIF v_conj = 'VEHICULOS' THEN
            OPEN p_cursor FOR
                SELECT * FROM (
                    SELECT ve.placa_vehiculo, ve.ci, pe.nombre || ' ' || pe.apellido AS propietario,
                           ve.id_tipo_vehiculo, tv.nombre AS tipo_vehiculo, ve.estado,
                           r.marca, r.modelo, r.capacidad_tanque, r.ci_propietario
                      FROM vehiculo ve
                      JOIN persona pe       ON pe.ci = ve.ci
                      JOIN tipo_vehiculo tv ON tv.id_tipo_vehiculo = ve.id_tipo_vehiculo
                      LEFT JOIN ruat r      ON r.placa_vehiculo = ve.placa_vehiculo
                     ORDER BY ve.placa_vehiculo)
                 WHERE ROWNUM <= 20000;

        ELSIF v_conj = 'USUARIOS' THEN
            OPEN p_cursor FOR
                SELECT us.id_usuario, us.nombre_usuario, us.ci, pe.nombre || ' ' || pe.apellido AS nombre_completo,
                       us.rol, us.estado, us.intentos_fallidos, us.fecha_ultimo_acceso, us.id_estacion, us.id_planta,
                       CASE WHEN us.id_estacion IS NOT NULL THEN es.nombre
                            WHEN us.id_planta   IS NOT NULL THEN pl.nombre
                            ELSE 'Nacional (ANH)' END AS asignacion
                  FROM usuario_sistema us
                  JOIN persona pe                      ON pe.ci = us.ci
                  LEFT JOIN estacion_servicio es       ON es.id_estacion = us.id_estacion
                  LEFT JOIN planta_almacenamiento pl   ON pl.id_planta   = us.id_planta
                 ORDER BY us.id_usuario;

        -- ---------------- reglas y precios ----------------
        ELSIF v_conj = 'REGLAS_CUPO' THEN
            OPEN p_cursor FOR
                SELECT rc.id_regla_cupo, rc.id_regla, rg.nombre AS nombre_regla, rc.id_tipo_vehiculo, tv.nombre AS tipo_vehiculo,
                       rc.id_tipo_servicio, ts.nombre AS tipo_servicio, rc.grupo, rc.periodo_dias, rc.cantidad_maxima,
                       rc.fecha_inicio, rc.fecha_fin,
                       CASE WHEN rc.fecha_fin IS NULL OR rc.fecha_fin >= TRUNC(SYSDATE) THEN 'ACTIVO' ELSE 'CERRADA' END AS estado
                  FROM regla_cupo rc
                  JOIN regla rg         ON rg.id_regla = rc.id_regla
                  JOIN tipo_vehiculo tv ON tv.id_tipo_vehiculo = rc.id_tipo_vehiculo
                  JOIN tipo_servicio ts ON ts.id_tipo_servicio = rc.id_tipo_servicio
                 ORDER BY rc.id_regla_cupo;

        ELSIF v_conj = 'REGLAS_PRECIO' THEN
            OPEN p_cursor FOR
                SELECT rp.id_regla_precio, rp.id_regla, rg.nombre AS nombre_regla, rp.id_combustible, c.tipo AS combustible,
                       rp.precio_subvencionado, rp.fecha_inicio, rp.fecha_fin,
                       CASE WHEN rp.fecha_fin IS NULL OR rp.fecha_fin >= TRUNC(SYSDATE) THEN 'ACTIVO' ELSE 'CERRADA' END AS estado
                  FROM regla_precio rp
                  JOIN regla rg       ON rg.id_regla = rp.id_regla
                  JOIN combustible c  ON c.id_combustible = rp.id_combustible
                 ORDER BY rp.id_regla_precio;

        ELSIF v_conj = 'REGLAS_BIDON' THEN
            OPEN p_cursor FOR
                SELECT rb.id_regla_bidon, rb.id_regla, rg.nombre AS nombre_regla, rb.periodo_dias, rb.estado_subvencion,
                       rb.cantidad_tope, rb.cantidad_subvencionada, rb.fecha_inicio, rb.fecha_fin,
                       CASE WHEN rb.fecha_fin IS NULL OR rb.fecha_fin >= TRUNC(SYSDATE) THEN 'ACTIVO' ELSE 'CERRADA' END AS estado
                  FROM regla_bidon rb
                  JOIN regla rg ON rg.id_regla = rb.id_regla
                 ORDER BY rb.id_regla_bidon;

        ELSIF v_conj = 'PRECIOS_DIARIOS' THEN
            OPEN p_cursor FOR
                SELECT pd.id_precio_diario, pd.id_combustible, c.tipo AS combustible, pd.fecha,
                       pd.tipo_cambio_dolar, pd.precio_internacional_usd, pd.precio_internacional_bs
                  FROM precio_diario_referencia pd
                  JOIN combustible c ON c.id_combustible = pd.id_combustible
                 ORDER BY pd.fecha DESC, pd.id_combustible;

        -- ---------------- existencias ----------------
        ELSIF v_conj = 'EXISTENCIAS_SURTIDOR' THEN
            OPEN p_cursor FOR
                SELECT x.id_existencia, x.id_surtidor, 'SRT-' || LPAD(x.id_surtidor, 3, '0') AS surtidor,
                       s.id_estacion, e.nombre AS estacion, x.id_combustible, c.tipo AS combustible,
                       CASE c.grupo WHEN 'GAS' THEN 'm3' ELSE 'L' END AS unidad,
                       x.cantidad_disponible AS cantidad_medida,
                       GREATEST(PKG_OPERACIONES.existencia_estimada(x.id_surtidor, x.id_combustible, LOCALTIMESTAMP), 0) AS cantidad_disponible,
                       x.fecha_actualizacion, s.capacidad_maxima,
                       CASE WHEN s.capacidad_maxima IS NULL THEN NULL
                            ELSE ROUND(LEAST(GREATEST(PKG_OPERACIONES.existencia_estimada(x.id_surtidor, x.id_combustible, LOCALTIMESTAMP)
                                                      / s.capacidad_maxima * 100, 0), 100), 1) END AS porcentaje
                  FROM (SELECT es.*,
                               ROW_NUMBER() OVER (PARTITION BY es.id_surtidor, es.id_combustible
                                                  ORDER BY es.fecha_actualizacion DESC, es.id_existencia DESC) AS rn
                          FROM existencia_surtidor es) x
                  JOIN surtidor s          ON s.id_surtidor    = x.id_surtidor
                  JOIN estacion_servicio e ON e.id_estacion    = s.id_estacion
                  JOIN combustible c       ON c.id_combustible = x.id_combustible
                 WHERE x.rn = 1
                   AND (v_est IS NULL OR s.id_estacion = v_est)
                 ORDER BY e.nombre, x.id_surtidor, c.tipo;

        ELSIF v_conj = 'EXISTENCIAS_PLANTA' THEN
            OPEN p_cursor FOR
                SELECT x.id_existencia_planta, x.id_planta, pl.nombre AS planta, x.id_combustible, c.tipo AS combustible,
                       CASE c.grupo WHEN 'GAS' THEN 'm3' ELSE 'L' END AS unidad,
                       x.cantidad_disponible, x.fecha_actualizacion, pl.capacidad_maxima AS capacidad_maxima_planta,
                       ROUND(LEAST(GREATEST(x.cantidad_disponible / pl.capacidad_maxima * 100, 0), 100), 1) AS porcentaje
                  FROM (SELECT ep.*,
                               ROW_NUMBER() OVER (PARTITION BY ep.id_planta, ep.id_combustible
                                                  ORDER BY ep.fecha_actualizacion DESC, ep.id_existencia_planta DESC) AS rn
                          FROM existencia_planta ep) x
                  JOIN planta_almacenamiento pl ON pl.id_planta = x.id_planta
                  JOIN combustible c            ON c.id_combustible = x.id_combustible
                 WHERE x.rn = 1
                   AND (v_pl IS NULL OR x.id_planta = v_pl)
                 ORDER BY pl.nombre, c.tipo;

        -- ---------------- movimientos ----------------
        ELSIF v_conj = 'VENTAS' THEN
            OPEN p_cursor FOR
                SELECT * FROM (
                    SELECT v.id_venta, v.fecha_hora, v.id_usuario, us.nombre_usuario AS usuario,
                           e.id_estacion, e.nombre AS estacion, e.ciudad, e.departamento,
                           s.id_surtidor, 'SRT-' || LPAD(s.id_surtidor, 3, '0') AS surtidor,
                           di.id_dispensador, di.numero_manguera,
                           'SRT-' || LPAD(s.id_surtidor, 3, '0') || ' - ' || di.numero_manguera || ' - ' || c.tipo AS dispensador_label,
                           c.id_combustible, c.tipo AS combustible, c.grupo,
                           CASE c.grupo WHEN 'GAS' THEN 'm3' ELSE 'L' END AS unidad,
                           v.placa_vehiculo AS placa,
                           CASE WHEN v.id_regla_bidon IS NOT NULL THEN NULL ELSE tv.nombre END AS tipo_vehiculo,
                           CASE WHEN v.id_regla_bidon IS NOT NULL THEN NULL ELSE ts.nombre END AS tipo_servicio,
                           r.capacidad_tanque,
                           CASE WHEN v_mask = 1
                                THEN LPAD('*', GREATEST(LENGTH(v.ci_comprador) - 3, 0), '*') || SUBSTR(v.ci_comprador, -3)
                                ELSE v.ci_comprador END AS ci_comprador,
                           v.cantidad, v.precio_unitario, v.monto_total, v.tipo_precio, v.huella_verificada,
                           CASE WHEN v.id_regla_bidon IS NOT NULL THEN 1 ELSE 0 END AS es_bidon,
                           v.id_regla_cupo, v.id_regla_precio, v.id_regla_bidon
                      FROM venta v
                      JOIN dispensador di      ON di.id_dispensador = v.id_dispensador
                      JOIN surtidor s          ON s.id_surtidor     = di.id_surtidor
                      JOIN estacion_servicio e ON e.id_estacion     = s.id_estacion
                      JOIN combustible c       ON c.id_combustible  = di.id_combustible
                      LEFT JOIN vehiculo ve    ON ve.placa_vehiculo = v.placa_vehiculo
                      LEFT JOIN tipo_vehiculo tv ON tv.id_tipo_vehiculo = ve.id_tipo_vehiculo
                      LEFT JOIN ruat r         ON r.placa_vehiculo  = v.placa_vehiculo
                      LEFT JOIN tipo_servicio ts ON ts.id_tipo_servicio = r.id_tipo_servicio
                      LEFT JOIN usuario_sistema us ON us.id_usuario = v.id_usuario
                     WHERE (v_uid IS NULL OR v.id_usuario = v_uid)
                       AND (v_est IS NULL OR e.id_estacion = v_est)
                       AND (v_desde IS NULL OR v.fecha_hora >= v_desde)
                       AND (v_hasta IS NULL OR v.fecha_hora < v_hasta + 1)
                     ORDER BY v.fecha_hora DESC, v.id_venta DESC)
                 WHERE ROWNUM <= 20000;

        ELSIF v_conj = 'ALERTAS' THEN
            OPEN p_cursor FOR
                SELECT * FROM (
                    SELECT x.id_alerta, x.fecha_hora, x.tipo_alerta, x.descripcion, x.estado, x.placa, x.id_venta,
                           CASE WHEN v_mask = 1 AND x.ci IS NOT NULL
                                THEN LPAD('*', GREATEST(LENGTH(x.ci) - 3, 0), '*') || SUBSTR(x.ci, -3)
                                ELSE x.ci END AS ci,
                           x.id_estacion, e.nombre AS estacion, e.departamento, x.ancla
                      FROM (
                            SELECT a.id_alerta, a.fecha_hora, a.tipo_alerta, a.descripcion, a.estado,
                                   NVL(a.placa_vehiculo, v.placa_vehiculo) AS placa, a.id_venta,
                                   NVL(a.ci, v.ci_comprador) AS ci,
                                   COALESCE(
                                       (SELECT s1.id_estacion
                                          FROM dispensador d1 JOIN surtidor s1 ON s1.id_surtidor = d1.id_surtidor
                                         WHERE d1.id_dispensador = v.id_dispensador),
                                       CASE
                                           WHEN a.placa_vehiculo IS NOT NULL THEN
                                               (SELECT s2.id_estacion
                                                  FROM venta v2
                                                  JOIN dispensador d2 ON d2.id_dispensador = v2.id_dispensador
                                                  JOIN surtidor s2    ON s2.id_surtidor    = d2.id_surtidor
                                                 WHERE v2.placa_vehiculo = a.placa_vehiculo
                                                   AND v2.fecha_hora <= a.fecha_hora
                                                 ORDER BY v2.fecha_hora DESC
                                                 FETCH FIRST 1 ROW ONLY)
                                           WHEN a.ci IS NOT NULL THEN
                                               (SELECT s3.id_estacion
                                                  FROM venta v3
                                                  JOIN dispensador d3 ON d3.id_dispensador = v3.id_dispensador
                                                  JOIN surtidor s3    ON s3.id_surtidor    = d3.id_surtidor
                                                 WHERE v3.ci_comprador = a.ci
                                                   AND v3.fecha_hora <= a.fecha_hora
                                                 ORDER BY v3.fecha_hora DESC
                                                 FETCH FIRST 1 ROW ONLY)
                                       END) AS id_estacion,
                                   CASE WHEN a.id_venta IS NOT NULL THEN 'VENTA'
                                        WHEN a.placa_vehiculo IS NOT NULL THEN 'PLACA'
                                        ELSE 'CI' END AS ancla
                              FROM alerta a
                              LEFT JOIN venta v ON v.id_venta = a.id_venta
                           ) x
                      LEFT JOIN estacion_servicio e ON e.id_estacion = x.id_estacion
                     WHERE (v_est IS NULL OR x.id_estacion = v_est)
                     ORDER BY x.fecha_hora DESC, x.id_alerta DESC)
                 WHERE ROWNUM <= 20000;

        ELSIF v_conj = 'DESPACHOS' THEN
            OPEN p_cursor FOR
                SELECT * FROM (
                    SELECT ds.id_despacho, ds.fecha_hora, ds.id_planta, pl.nombre AS planta, ds.placa_cisterna,
                           NVL(ds.placa_cisterna, 'DUCTO') AS cisterna_placa,
                           pe.nombre || ' ' || pe.apellido AS conductor, co.licencia,
                           ds.id_surtidor, 'SRT-' || LPAD(ds.id_surtidor, 3, '0') AS surtidor,
                           s.id_estacion, e.nombre AS estacion,
                           e.nombre || ' (SRT-' || LPAD(ds.id_surtidor, 3, '0') || ')' AS surtidor_destino,
                           ds.id_combustible, c.tipo AS combustible,
                           CASE c.grupo WHEN 'GAS' THEN 'm3' ELSE 'L' END AS unidad,
                           ds.cantidad, ds.estado, ds.id_usuario, us.nombre_usuario AS usuario
                      FROM despacho ds
                      JOIN planta_almacenamiento pl ON pl.id_planta = ds.id_planta
                      JOIN surtidor s               ON s.id_surtidor = ds.id_surtidor
                      JOIN estacion_servicio e      ON e.id_estacion = s.id_estacion
                      JOIN combustible c            ON c.id_combustible = ds.id_combustible
                      LEFT JOIN cisterna ci_        ON ci_.placa_cisterna = ds.placa_cisterna
                      LEFT JOIN conductor co        ON co.id_conductor = ci_.id_conductor
                      LEFT JOIN persona pe          ON pe.ci = co.ci
                      LEFT JOIN usuario_sistema us  ON us.id_usuario = ds.id_usuario
                     WHERE (v_uid IS NULL OR ds.id_usuario = v_uid)
                       AND (v_desde IS NULL OR ds.fecha_hora >= v_desde)
                       AND (v_hasta IS NULL OR ds.fecha_hora < v_hasta + 1)
                     ORDER BY ds.fecha_hora DESC, ds.id_despacho DESC)
                 WHERE ROWNUM <= 20000;

        -- ---------------- auditoria (solo lectura) ----------------
        ELSIF v_conj = 'AUDITORIA' THEN
            OPEN p_cursor FOR
                SELECT * FROM (
                    SELECT g.id_auditoria, g.ci, g.accion, g.id_registro_afectado, g.fecha_hora, g.ip_origen, g.modulo,
                           pe.nombre || ' ' || pe.apellido AS nombre_persona
                      FROM auditoria_general g
                      LEFT JOIN persona pe ON pe.ci = g.ci
                     ORDER BY g.fecha_hora DESC, g.id_auditoria DESC)
                 WHERE ROWNUM <= 20000;

        ELSIF v_conj = 'AUDITORIA_DETALLE' THEN
            IF v_modulo = 'VENTA' THEN
                OPEN p_cursor FOR
                    SELECT id_auditoria, DBMS_LOB.SUBSTR(datos_nuevos, 4000, 1) AS datos_nuevos,
                           DBMS_LOB.SUBSTR(datos_anteriores, 4000, 1) AS datos_anteriores
                      FROM auditoria_venta WHERE id_auditoria = v_id_aud;
            ELSIF v_modulo = 'DESPACHO' THEN
                OPEN p_cursor FOR
                    SELECT id_auditoria, DBMS_LOB.SUBSTR(datos_nuevos, 4000, 1) AS datos_nuevos,
                           DBMS_LOB.SUBSTR(datos_anteriores, 4000, 1) AS datos_anteriores
                      FROM auditoria_despacho WHERE id_auditoria = v_id_aud;
            ELSIF v_modulo = 'REGLA' THEN
                OPEN p_cursor FOR
                    SELECT id_auditoria, DBMS_LOB.SUBSTR(datos_nuevos, 4000, 1) AS datos_nuevos,
                           DBMS_LOB.SUBSTR(datos_anteriores, 4000, 1) AS datos_anteriores
                      FROM auditoria_regla WHERE id_auditoria = v_id_aud;
            ELSE
                OPEN p_cursor FOR
                    SELECT CAST(NULL AS NUMBER) AS id_auditoria, CAST(NULL AS VARCHAR2(10)) AS datos_nuevos,
                           CAST(NULL AS VARCHAR2(10)) AS datos_anteriores
                      FROM dual WHERE 1 = 0;
            END IF;

        ELSE
            RAISE_APPLICATION_ERROR(-20103, 'Conjunto de datos desconocido: ' || v_conj || '.');
        END IF;
    END listar;

    ----------------------------------------------------------------------
    -- GUARDAR: auxiliares
    ----------------------------------------------------------------------
    PROCEDURE cambiar_estado (ses t_ses, p_ent VARCHAR2, p_tabla VARCHAR2, p_pk VARCHAR2, p_clave VARCHAR2,
                              p_nuevo VARCHAR2, p_validos VARCHAR2, p_msg OUT VARCHAR2) IS
        v_ant VARCHAR2(30);
    BEGIN
        IF p_nuevo IS NULL OR INSTR(',' || p_validos || ',', ',' || p_nuevo || ',') = 0 THEN
            RAISE_APPLICATION_ERROR(-20111, 'Estado invalido para ' || p_ent || ': ' || NVL(p_nuevo, '(vacio)') || '.');
        END IF;
        BEGIN
            EXECUTE IMMEDIATE 'SELECT estado FROM ' || p_tabla || ' WHERE ' || p_pk || ' = :1' INTO v_ant USING p_clave;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20110, 'No existe ' || p_ent || ' con clave ' || p_clave || '.');
        END;
        EXECUTE IMMEDIATE 'UPDATE ' || p_tabla || ' SET estado = :1 WHERE ' || p_pk || ' = :2' USING p_nuevo, p_clave;
        IF p_ent = 'USUARIO' AND p_nuevo = 'ACTIVO' THEN
            UPDATE usuario_sistema SET intentos_fallidos = 0 WHERE id_usuario = TO_NUMBER(p_clave);
        END IF;
        aud(ses.ci, 'UPDATE', p_ent, p_clave, 'ESTADO=' || p_nuevo, 'ESTADO=' || v_ant);
        p_msg := p_ent || ' ' || p_clave || ': estado ' || v_ant || ' -> ' || p_nuevo || '.';
    END cambiar_estado;

    -- Cierra la vigencia de una regla abierta (fecha_fin = p_fin o hoy)
    PROCEDURE cerrar_vigencia (ses t_ses, p_tabla VARCHAR2, p_pk VARCHAR2, p_clave VARCHAR2,
                               p_fin DATE, p_msg OUT VARCHAR2) IS
        v_inicio  DATE;
        v_fin_ant DATE;
        v_regla   NUMBER;
        v_fin     DATE := NVL(p_fin, TRUNC(SYSDATE));
    BEGIN
        BEGIN
            EXECUTE IMMEDIATE 'SELECT fecha_inicio, fecha_fin, id_regla FROM ' || p_tabla || ' WHERE ' || p_pk || ' = :1'
                INTO v_inicio, v_fin_ant, v_regla USING p_clave;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20110, 'No existe la regla indicada.');
        END;
        IF v_fin_ant IS NOT NULL THEN
            RAISE_APPLICATION_ERROR(-20131, 'La regla ya esta cerrada.');
        END IF;
        IF v_fin < v_inicio THEN
            RAISE_APPLICATION_ERROR(-20131, 'La fecha de cierre no puede ser anterior al inicio.');
        END IF;
        EXECUTE IMMEDIATE 'UPDATE ' || p_tabla || ' SET fecha_fin = :1 WHERE ' || p_pk || ' = :2' USING v_fin, p_clave;
        aud(ses.ci, 'UPDATE', 'REGLA', TO_CHAR(v_regla), 'FECHA_FIN=' || TO_CHAR(v_fin, 'YYYY-MM-DD'), 'FECHA_FIN=', v_regla);
        p_msg := 'Regla ' || p_clave || ' cerrada al ' || TO_CHAR(v_fin, 'YYYY-MM-DD') || '.';
    END cerrar_vigencia;

    ----------------------------------------------------------------------
    -- GUARDAR: una rutina por entidad
    ----------------------------------------------------------------------
    PROCEDURE g_persona (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
    BEGIN
        IF p_accion = 'CREAR' THEN
            IF d.ci IS NULL OR d.nombre IS NULL OR d.apellido IS NULL THEN oblig('CI, NOMBRE y APELLIDO'); END IF;
            INSERT INTO persona (ci, nombre, apellido, telefono, correo, direccion)
            VALUES (TRIM(d.ci), d.nombre, d.apellido, d.telefono, d.correo, d.direccion);
            aud(ses.ci, 'INSERT', 'PERSONA', TRIM(d.ci), 'CI=' || TRIM(d.ci));
            p_msg := 'Persona registrada.';
        ELSIF p_accion = 'ACTUALIZAR' THEN
            UPDATE persona
               SET nombre = NVL(d.nombre, nombre), apellido = NVL(d.apellido, apellido),
                   telefono = d.telefono, correo = d.correo, direccion = d.direccion
             WHERE ci = p_clave;
            IF SQL%ROWCOUNT = 0 THEN RAISE_APPLICATION_ERROR(-20110, 'No existe la persona ' || p_clave || '.'); END IF;
            aud(ses.ci, 'UPDATE', 'PERSONA', p_clave, 'CI=' || p_clave);
            p_msg := 'Persona actualizada.';
        ELSIF p_accion = 'CAMBIAR_ESTADO' THEN
            cambiar_estado(ses, 'PERSONA', 'PERSONA', 'CI', p_clave, d.estado, 'ACTIVO,INACTIVO', p_msg);
        ELSE
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para PERSONA: ' || p_accion || '.');
        END IF;
    END g_persona;

    PROCEDURE g_vehiculo (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_placa VARCHAR2(20) := UPPER(TRIM(d.placa));
    BEGIN
        IF p_accion = 'CREAR' THEN
            IF v_placa IS NULL OR d.ci IS NULL OR d.id_tipo_vehiculo IS NULL THEN oblig('PLACA_VEHICULO, CI e ID_TIPO_VEHICULO'); END IF;
            INSERT INTO vehiculo (placa_vehiculo, ci, id_tipo_vehiculo) VALUES (v_placa, TRIM(d.ci), d.id_tipo_vehiculo);
            aud(ses.ci, 'INSERT', 'VEHICULO', v_placa, 'PLACA=' || v_placa || ';CI=' || TRIM(d.ci));
            p_msg := 'Vehiculo registrado.';
        ELSIF p_accion = 'CAMBIAR_ESTADO' THEN
            cambiar_estado(ses, 'VEHICULO', 'VEHICULO', 'PLACA_VEHICULO', p_clave, d.estado, 'ACTIVO,INACTIVO', p_msg);
        ELSE
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para VEHICULO: ' || p_accion || '.');
        END IF;
    END g_vehiculo;

    PROCEDURE g_ruat (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_placa VARCHAR2(20) := UPPER(TRIM(d.placa));
        v_id    NUMBER;
    BEGIN
        IF p_accion <> 'CREAR' THEN
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para RUAT: ' || p_accion || '.');
        END IF;
        IF v_placa IS NULL OR d.marca IS NULL OR d.modelo IS NULL OR d.capacidad_tanque IS NULL
           OR d.id_tipo_servicio IS NULL OR d.ci_propietario IS NULL OR d.id_combustible IS NULL THEN
            oblig('PLACA_VEHICULO, MARCA, MODELO, CAPACIDAD_TANQUE, ID_TIPO_SERVICIO, CI_PROPIETARIO e ID_COMBUSTIBLE');
        END IF;
        IF d.capacidad_tanque <= 0 THEN
            RAISE_APPLICATION_ERROR(-20122, 'La capacidad del tanque debe ser mayor que cero.');
        END IF;
        INSERT INTO ruat (placa_vehiculo, marca, modelo, anio, color, capacidad_tanque, id_tipo_servicio,
                          ci_propietario, id_combustible, cilindrada)
        VALUES (v_placa, d.marca, d.modelo, d.anio, d.color, d.capacidad_tanque, d.id_tipo_servicio,
                TRIM(d.ci_propietario), d.id_combustible, d.cilindrada)
        RETURNING id_ruat INTO v_id;
        aud(ses.ci, 'INSERT', 'RUAT', TO_CHAR(v_id), 'PLACA=' || v_placa || ';CI_PROPIETARIO=' || TRIM(d.ci_propietario));
        p_msg := 'Registro RUAT creado.';
    END g_ruat;

    PROCEDURE g_usuario (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_n    NUMBER;
        v_est  NUMBER;
        v_pl   NUMBER;
        v_id   NUMBER;
    BEGIN
        IF p_accion = 'CAMBIAR_ESTADO' THEN
            cambiar_estado(ses, 'USUARIO', 'USUARIO_SISTEMA', 'ID_USUARIO', p_clave, d.estado, 'ACTIVO,BLOQUEADO,INACTIVO', p_msg);
            RETURN;
        END IF;
        IF p_accion NOT IN ('CREAR', 'ACTUALIZAR') THEN
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para USUARIO: ' || p_accion || '.');
        END IF;

        IF d.rol IS NULL OR d.rol NOT IN ('ADMIN_SISTEMA', 'SUPERVISOR_ANH', 'ADMIN_ESTACION', 'CAJERO', 'RESP_DESPACHO', 'AUDITOR') THEN
            RAISE_APPLICATION_ERROR(-20124, 'Rol invalido.');
        END IF;
        IF d.rol IN ('CAJERO', 'ADMIN_ESTACION') AND d.id_estacion IS NULL THEN
            RAISE_APPLICATION_ERROR(-20125, 'Los roles de estacion requieren una estacion asignada.');
        END IF;
        IF d.rol = 'RESP_DESPACHO' AND d.id_planta IS NULL THEN
            RAISE_APPLICATION_ERROR(-20125, 'El rol RESP_DESPACHO requiere una planta asignada.');
        END IF;
        v_est := CASE WHEN d.rol IN ('CAJERO', 'ADMIN_ESTACION') THEN d.id_estacion END;
        v_pl  := CASE WHEN d.rol = 'RESP_DESPACHO' THEN d.id_planta END;

        IF p_accion = 'CREAR' THEN
            IF d.ci IS NULL OR d.nombre_usuario IS NULL OR d.clave IS NULL THEN oblig('CI, NOMBRE_USUARIO y CLAVE'); END IF;
            SELECT COUNT(*) INTO v_n FROM persona WHERE ci = TRIM(d.ci);
            IF v_n = 0 THEN
                RAISE_APPLICATION_ERROR(-20121, 'La persona (CI) no existe. Registrela primero en Personas.');
            END IF;
            SELECT COUNT(*) INTO v_n FROM usuario_sistema WHERE ci = TRIM(d.ci);
            IF v_n > 0 THEN
                RAISE_APPLICATION_ERROR(-20120, 'Esa persona ya tiene un usuario del sistema.');
            END IF;
            SELECT COUNT(*) INTO v_n FROM usuario_sistema WHERE LOWER(nombre_usuario) = LOWER(TRIM(d.nombre_usuario));
            IF v_n > 0 THEN
                RAISE_APPLICATION_ERROR(-20120, 'El nombre de usuario ya existe.');
            END IF;
            IF LENGTH(d.clave) < 8 THEN
                RAISE_APPLICATION_ERROR(-20123, 'La contrasena inicial debe tener al menos 8 caracteres.');
            END IF;
            INSERT INTO usuario_sistema (ci, nombre_usuario, clave_hash, rol, id_estacion, id_planta)
            VALUES (TRIM(d.ci), TRIM(d.nombre_usuario), generar_hash(d.clave), d.rol, v_est, v_pl)
            RETURNING id_usuario INTO v_id;
            aud(ses.ci, 'INSERT', 'USUARIO', TO_CHAR(v_id), 'USUARIO=' || TRIM(d.nombre_usuario) || ';ROL=' || d.rol);
            p_msg := 'Usuario creado (ID ' || v_id || ').';
        ELSE
            IF d.clave IS NOT NULL AND LENGTH(d.clave) < 8 THEN
                RAISE_APPLICATION_ERROR(-20123, 'La contrasena debe tener al menos 8 caracteres.');
            END IF;
            UPDATE usuario_sistema
               SET rol = d.rol, id_estacion = v_est, id_planta = v_pl,
                   clave_hash = CASE WHEN d.clave IS NOT NULL THEN generar_hash(d.clave) ELSE clave_hash END,
                   fecha_cambio_clave = CASE WHEN d.clave IS NOT NULL THEN SYSDATE ELSE fecha_cambio_clave END
             WHERE id_usuario = TO_NUMBER(p_clave);
            IF SQL%ROWCOUNT = 0 THEN
                RAISE_APPLICATION_ERROR(-20110, 'No existe el usuario ' || p_clave || '.');
            END IF;
            aud(ses.ci, 'UPDATE', 'USUARIO', p_clave,
                'ROL=' || d.rol || CASE WHEN d.clave IS NOT NULL THEN ';CLAVE_CAMBIADA=SI' END);
            p_msg := 'Usuario ' || p_clave || ' actualizado.';
        END IF;
    END g_usuario;

    PROCEDURE g_estacion (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_id NUMBER;
    BEGIN
        IF p_accion = 'CREAR' THEN
            IF d.nombre IS NULL OR d.direccion IS NULL THEN oblig('NOMBRE y DIRECCION'); END IF;
            INSERT INTO estacion_servicio (nombre, direccion, ciudad, departamento, latitud, longitud)
            VALUES (d.nombre, d.direccion, d.ciudad, d.departamento, d.latitud, d.longitud)
            RETURNING id_estacion INTO v_id;
            aud(ses.ci, 'INSERT', 'ESTACION', TO_CHAR(v_id), 'NOMBRE=' || d.nombre);
            p_msg := 'Estacion creada (ID ' || v_id || ').';
        ELSIF p_accion = 'CAMBIAR_ESTADO' THEN
            cambiar_estado(ses, 'ESTACION', 'ESTACION_SERVICIO', 'ID_ESTACION', p_clave, d.estado, 'ACTIVO,INACTIVO', p_msg);
        ELSE
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para ESTACION: ' || p_accion || '.');
        END IF;
    END g_estacion;

    -- v3: familia de un surtidor = familia de los combustibles que tiene en existencia_surtidor y dispensador.
    -- Devuelve GASOLINA | DIESEL | GNV, 'MIXTO' si hay mas de una, o NULL si aun no tiene ninguno.
    FUNCTION familia_surtidor (p_id NUMBER) RETURN VARCHAR2 IS
        v_n NUMBER;
        v_f VARCHAR2(20);
    BEGIN
        SELECT COUNT(DISTINCT c.familia), MIN(c.familia) INTO v_n, v_f
          FROM (SELECT id_combustible FROM existencia_surtidor WHERE id_surtidor = p_id
                UNION
                SELECT id_combustible FROM dispensador WHERE id_surtidor = p_id) x
          JOIN combustible c ON c.id_combustible = x.id_combustible;
        IF v_n = 0 THEN RETURN NULL; END IF;
        IF v_n > 1 THEN RETURN 'MIXTO'; END IF;
        RETURN v_f;
    END familia_surtidor;

    -- v3: un combustible solo puede ir en un surtidor de su misma familia (los MIXTO anteriores no se restringen).
    PROCEDURE exigir_familia (p_id_surtidor NUMBER, p_id_combustible NUMBER) IS
        v_fs VARCHAR2(20);
        v_fc VARCHAR2(20);
    BEGIN
        v_fs := familia_surtidor(p_id_surtidor);
        IF v_fs IS NULL OR v_fs = 'MIXTO' THEN RETURN; END IF;
        SELECT familia INTO v_fc FROM combustible WHERE id_combustible = p_id_combustible;
        IF v_fc <> v_fs THEN
            RAISE_APPLICATION_ERROR(-20125, 'El surtidor es de tipo ' || v_fs
                || ': solo admite combustibles de esa familia (el elegido es ' || v_fc || ').');
        END IF;
    EXCEPTION WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20121, 'El combustible no existe.');
    END exigir_familia;

    PROCEDURE g_surtidor (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_id   NUMBER;
        v_n    NUMBER;
        v_est  NUMBER;
        v_ant  NUMBER;
        v_disp NUMBER;
        v_exis NUMBER;
        v_desp NUMBER;
    BEGIN
        IF p_accion = 'CREAR' THEN
            IF d.id_estacion IS NULL THEN oblig('ID_ESTACION'); END IF;
            -- v3: el tipo (familia) y la capacidad son obligatorios
            IF d.familia IS NULL THEN oblig('FAMILIA (GASOLINA, DIESEL o GNV)'); END IF;
            IF d.familia NOT IN ('GASOLINA', 'DIESEL', 'GNV') THEN
                RAISE_APPLICATION_ERROR(-20111, 'FAMILIA debe ser GASOLINA, DIESEL o GNV.');
            END IF;
            IF d.capacidad_maxima IS NULL THEN oblig('CAPACIDAD_MAXIMA'); END IF;
            exigir_estacion(ses, d.id_estacion);
            IF d.capacidad_maxima <= 0 THEN
                RAISE_APPLICATION_ERROR(-20122, 'La capacidad maxima debe ser mayor que cero.');
            END IF;
            INSERT INTO surtidor (id_estacion, capacidad_maxima) VALUES (d.id_estacion, d.capacidad_maxima)
            RETURNING id_surtidor INTO v_id;
            -- una medicion inicial en 0 por cada combustible activo de la familia: asi el surtidor nace con su tipo
            INSERT INTO existencia_surtidor (id_surtidor, id_combustible, cantidad_disponible)
            SELECT v_id, id_combustible, 0 FROM combustible WHERE familia = d.familia AND estado = 'ACTIVO';
            IF SQL%ROWCOUNT = 0 THEN
                RAISE_APPLICATION_ERROR(-20121, 'No hay combustibles activos de la familia ' || d.familia || '.');
            END IF;
            aud(ses.ci, 'INSERT', 'SURTIDOR', TO_CHAR(v_id), 'ESTACION=' || d.id_estacion || ';FAMILIA=' || d.familia);
            p_msg := 'Surtidor creado (ID ' || v_id || ', tipo ' || d.familia || ').';
        ELSIF p_accion = 'EDITAR' THEN
            -- v2 (24b): solo cambia CAPACIDAD_MAXIMA
            v_id := TO_NUMBER(p_clave);
            SELECT COUNT(*) INTO v_n FROM surtidor WHERE id_surtidor = v_id;
            IF v_n = 0 THEN
                RAISE_APPLICATION_ERROR(-20110, 'No existe SURTIDOR con clave ' || p_clave || '.');
            END IF;
            exigir_estacion(ses, estacion_de_surtidor(v_id));
            IF d.capacidad_maxima IS NULL THEN oblig('CAPACIDAD_MAXIMA'); END IF;
            IF d.capacidad_maxima <= 0 THEN
                RAISE_APPLICATION_ERROR(-20122, 'La capacidad maxima debe ser mayor que cero.');
            END IF;
            SELECT capacidad_maxima INTO v_ant FROM surtidor WHERE id_surtidor = v_id;
            -- v3: la capacidad no puede quedar por debajo de lo que ya hay en el tanque (combustibles liquidos)
            SELECT NVL(MAX(GREATEST(PKG_OPERACIONES.existencia_estimada(v_id, c.id_combustible, LOCALTIMESTAMP), 0)), 0)
              INTO v_est
              FROM combustible c
             WHERE c.grupo = 'LIQUIDO'
               AND EXISTS (SELECT 1 FROM dispensador di WHERE di.id_surtidor = v_id AND di.id_combustible = c.id_combustible);
            IF d.capacidad_maxima < v_est THEN
                RAISE_APPLICATION_ERROR(-20122, 'La capacidad (' || d.capacidad_maxima
                    || ') no puede ser menor que la existencia actual del tanque (' || ROUND(v_est, 1) || ').');
            END IF;
            UPDATE surtidor SET capacidad_maxima = d.capacidad_maxima WHERE id_surtidor = v_id;
            aud(ses.ci, 'UPDATE', 'SURTIDOR', TO_CHAR(v_id),
                'CAPACIDAD_MAXIMA=' || d.capacidad_maxima, 'CAPACIDAD_MAXIMA=' || v_ant);
            p_msg := 'Surtidor ' || v_id || ' actualizado (capacidad maxima ' || d.capacidad_maxima || ').';
        ELSIF p_accion = 'ELIMINAR' THEN
            -- v2 (24b): solo si no tiene historial; si lo tiene, hay que Inactivar
            v_id := TO_NUMBER(p_clave);
            SELECT COUNT(*) INTO v_n FROM surtidor WHERE id_surtidor = v_id;
            IF v_n = 0 THEN
                RAISE_APPLICATION_ERROR(-20110, 'No existe SURTIDOR con clave ' || p_clave || '.');
            END IF;
            v_est := estacion_de_surtidor(v_id);
            exigir_estacion(ses, v_est);
            SELECT COUNT(*) INTO v_disp FROM dispensador         WHERE id_surtidor = v_id;
            -- v3: las mediciones iniciales en 0 (las crea CREAR) no impiden borrar; si hay stock registrado, si
            SELECT COUNT(*) INTO v_exis FROM existencia_surtidor WHERE id_surtidor = v_id AND cantidad_disponible > 0;
            SELECT COUNT(*) INTO v_desp FROM despacho            WHERE id_surtidor = v_id;
            IF v_disp + v_exis + v_desp > 0 THEN
                RAISE_APPLICATION_ERROR(-20140, 'No se puede eliminar SURTIDOR ' || v_id || ': tiene '
                    || v_disp || ' dispensador(es), ' || v_exis || ' medicion(es) de existencia, '
                    || v_desp || ' despacho(s) asociados (historial). Use Inactivar para conservarlo.');
            END IF;
            DELETE FROM existencia_surtidor WHERE id_surtidor = v_id;   -- solo mediciones en 0
            DELETE FROM surtidor WHERE id_surtidor = v_id;
            aud(ses.ci, 'DELETE', 'SURTIDOR', TO_CHAR(v_id), NULL, 'ESTACION=' || v_est);
            p_msg := 'SURTIDOR ' || v_id || ' eliminado.';
        ELSIF p_accion = 'CAMBIAR_ESTADO' THEN
            exigir_estacion(ses, estacion_de_surtidor(TO_NUMBER(p_clave)));
            cambiar_estado(ses, 'SURTIDOR', 'SURTIDOR', 'ID_SURTIDOR', p_clave, d.estado, 'ACTIVO,INACTIVO', p_msg);
        ELSE
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para SURTIDOR: ' || p_accion || '.');
        END IF;
    END g_surtidor;

    PROCEDURE g_dispensador (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_id    NUMBER;
        v_surt  NUMBER;
        v_n     NUMBER;
        v_comb  NUMBER;
        v_mang  VARCHAR2(30);
        v_nuevo_comb NUMBER;
        v_nueva_mang VARCHAR2(30);
    BEGIN
        IF p_accion = 'CREAR' THEN
            IF d.id_surtidor IS NULL OR d.id_combustible IS NULL OR d.numero_manguera IS NULL THEN
                oblig('ID_SURTIDOR, ID_COMBUSTIBLE y NUMERO_MANGUERA');
            END IF;
            exigir_estacion(ses, estacion_de_surtidor(d.id_surtidor));
            exigir_familia(d.id_surtidor, d.id_combustible);
            INSERT INTO dispensador (id_surtidor, id_combustible, numero_manguera)
            VALUES (d.id_surtidor, d.id_combustible, d.numero_manguera)
            RETURNING id_dispensador INTO v_id;
            aud(ses.ci, 'INSERT', 'DISPENSADOR', TO_CHAR(v_id), 'SURTIDOR=' || d.id_surtidor || ';MANGUERA=' || d.numero_manguera);
            p_msg := 'Dispensador creado (ID ' || v_id || ').';
        ELSIF p_accion = 'EDITAR' THEN
            -- v2 (24b): solo cambia ID_COMBUSTIBLE y NUMERO_MANGUERA
            v_id := TO_NUMBER(p_clave);
            BEGIN
                SELECT id_surtidor, id_combustible, numero_manguera INTO v_surt, v_comb, v_mang
                  FROM dispensador WHERE id_dispensador = v_id;
            EXCEPTION WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20110, 'No existe DISPENSADOR con clave ' || p_clave || '.');
            END;
            exigir_estacion(ses, estacion_de_surtidor(v_surt));
            IF d.id_combustible IS NULL AND d.numero_manguera IS NULL THEN
                oblig('ID_COMBUSTIBLE o NUMERO_MANGUERA');
            END IF;
            v_nuevo_comb := NVL(d.id_combustible, v_comb);
            v_nueva_mang := NVL(TRIM(d.numero_manguera), v_mang);
            SELECT COUNT(*) INTO v_n FROM combustible WHERE id_combustible = v_nuevo_comb;
            IF v_n = 0 THEN
                RAISE_APPLICATION_ERROR(-20121, 'El combustible no existe.');
            END IF;
            IF v_nuevo_comb <> v_comb THEN
                exigir_familia(v_surt, v_nuevo_comb);
            END IF;
            SELECT COUNT(*) INTO v_n FROM dispensador
             WHERE id_surtidor = v_surt AND numero_manguera = v_nueva_mang AND id_dispensador <> v_id;
            IF v_n > 0 THEN
                RAISE_APPLICATION_ERROR(-20120, 'Ese surtidor ya tiene una manguera con ese numero.');
            END IF;
            IF v_nuevo_comb <> v_comb THEN
                SELECT COUNT(*) INTO v_n FROM venta WHERE id_dispensador = v_id;
                IF v_n > 0 THEN
                    RAISE_APPLICATION_ERROR(-20141, 'El dispensador tiene ventas: no se puede cambiar su combustible. Desactivelo y cree uno nuevo.');
                END IF;
            END IF;
            UPDATE dispensador SET id_combustible = v_nuevo_comb, numero_manguera = v_nueva_mang
             WHERE id_dispensador = v_id;
            aud(ses.ci, 'UPDATE', 'DISPENSADOR', TO_CHAR(v_id),
                'COMBUSTIBLE=' || v_nuevo_comb || ';MANGUERA=' || v_nueva_mang,
                'COMBUSTIBLE=' || v_comb || ';MANGUERA=' || v_mang);
            p_msg := 'Dispensador ' || v_id || ' actualizado.';
        ELSIF p_accion = 'ELIMINAR' THEN
            -- v2 (24b): solo si no tiene ventas; si las tiene, hay que Inactivar
            v_id := TO_NUMBER(p_clave);
            BEGIN
                SELECT id_surtidor INTO v_surt FROM dispensador WHERE id_dispensador = v_id;
            EXCEPTION WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20110, 'No existe DISPENSADOR con clave ' || p_clave || '.');
            END;
            exigir_estacion(ses, estacion_de_surtidor(v_surt));
            SELECT COUNT(*) INTO v_n FROM venta WHERE id_dispensador = v_id;
            IF v_n > 0 THEN
                RAISE_APPLICATION_ERROR(-20140, 'No se puede eliminar DISPENSADOR ' || v_id || ': tiene '
                    || v_n || ' venta(s) asociadas (historial). Use Inactivar para conservarlo.');
            END IF;
            DELETE FROM dispensador WHERE id_dispensador = v_id;
            aud(ses.ci, 'DELETE', 'DISPENSADOR', TO_CHAR(v_id), NULL, 'SURTIDOR=' || v_surt);
            p_msg := 'DISPENSADOR ' || v_id || ' eliminado.';
        ELSIF p_accion = 'CAMBIAR_ESTADO' THEN
            BEGIN
                SELECT id_surtidor INTO v_surt FROM dispensador WHERE id_dispensador = TO_NUMBER(p_clave);
            EXCEPTION WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20110, 'No existe el dispensador ' || p_clave || '.');
            END;
            exigir_estacion(ses, estacion_de_surtidor(v_surt));
            cambiar_estado(ses, 'DISPENSADOR', 'DISPENSADOR', 'ID_DISPENSADOR', p_clave, d.estado, 'ACTIVO,INACTIVO', p_msg);
        ELSE
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para DISPENSADOR: ' || p_accion || '.');
        END IF;
    END g_dispensador;

    PROCEDURE g_planta (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_id NUMBER;
    BEGIN
        IF p_accion <> 'CREAR' THEN
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para PLANTA: ' || p_accion || '.');
        END IF;
        IF d.nombre IS NULL OR d.ubicacion IS NULL OR d.capacidad_maxima IS NULL THEN oblig('NOMBRE, UBICACION y CAPACIDAD_MAXIMA'); END IF;
        IF d.capacidad_maxima <= 0 THEN
            RAISE_APPLICATION_ERROR(-20122, 'La capacidad maxima debe ser mayor que cero.');
        END IF;
        INSERT INTO planta_almacenamiento (nombre, ubicacion, capacidad_maxima)
        VALUES (d.nombre, d.ubicacion, d.capacidad_maxima)
        RETURNING id_planta INTO v_id;
        aud(ses.ci, 'INSERT', 'PLANTA', TO_CHAR(v_id), 'NOMBRE=' || d.nombre);
        p_msg := 'Planta creada (ID ' || v_id || ').';
    END g_planta;

    PROCEDURE g_empresa (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_id NUMBER;
    BEGIN
        IF p_accion = 'CREAR' THEN
            IF d.nombre IS NULL OR d.nit IS NULL THEN oblig('NOMBRE y NIT'); END IF;
            INSERT INTO empresa_transporte (nombre, nit, telefono, direccion)
            VALUES (d.nombre, d.nit, d.telefono, d.direccion)
            RETURNING id_empresa INTO v_id;
            aud(ses.ci, 'INSERT', 'EMPRESA', TO_CHAR(v_id), 'NOMBRE=' || d.nombre);
            p_msg := 'Empresa creada (ID ' || v_id || ').';
        ELSIF p_accion = 'CAMBIAR_ESTADO' THEN
            cambiar_estado(ses, 'EMPRESA', 'EMPRESA_TRANSPORTE', 'ID_EMPRESA', p_clave, d.estado, 'ACTIVO,INACTIVO', p_msg);
        ELSE
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para EMPRESA: ' || p_accion || '.');
        END IF;
    END g_empresa;

    PROCEDURE g_conductor (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_id NUMBER;
    BEGIN
        IF p_accion = 'CREAR' THEN
            IF d.ci IS NULL OR d.licencia IS NULL THEN oblig('CI y LICENCIA'); END IF;
            INSERT INTO conductor (licencia, ci) VALUES (d.licencia, TRIM(d.ci))
            RETURNING id_conductor INTO v_id;
            aud(ses.ci, 'INSERT', 'CONDUCTOR', TO_CHAR(v_id), 'CI=' || TRIM(d.ci));
            p_msg := 'Conductor creado (ID ' || v_id || ').';
        ELSIF p_accion = 'CAMBIAR_ESTADO' THEN
            cambiar_estado(ses, 'CONDUCTOR', 'CONDUCTOR', 'ID_CONDUCTOR', p_clave, d.estado, 'ACTIVO,INACTIVO', p_msg);
        ELSE
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para CONDUCTOR: ' || p_accion || '.');
        END IF;
    END g_conductor;

    PROCEDURE g_cisterna (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_placa VARCHAR2(20) := UPPER(TRIM(d.placa_cisterna));
    BEGIN
        IF p_accion = 'CREAR' THEN
            IF v_placa IS NULL OR d.id_empresa IS NULL OR d.id_conductor IS NULL
               OR d.capacidad_combustible IS NULL OR d.unidad_medida IS NULL THEN
                oblig('PLACA_CISTERNA, ID_EMPRESA, ID_CONDUCTOR, CAPACIDAD_COMBUSTIBLE y UNIDAD_MEDIDA');
            END IF;
            IF d.capacidad_combustible <= 0 THEN
                RAISE_APPLICATION_ERROR(-20122, 'La capacidad debe ser mayor que cero.');
            END IF;
            IF d.unidad_medida NOT IN ('LITRO', 'M3') THEN
                RAISE_APPLICATION_ERROR(-20122, 'Unidad de medida invalida (LITRO o M3).');
            END IF;
            INSERT INTO cisterna (placa_cisterna, id_empresa, id_conductor, capacidad_combustible, unidad_medida)
            VALUES (v_placa, d.id_empresa, d.id_conductor, d.capacidad_combustible, d.unidad_medida);
            aud(ses.ci, 'INSERT', 'CISTERNA', v_placa, 'PLACA=' || v_placa);
            p_msg := 'Cisterna creada.';
        ELSIF p_accion = 'CAMBIAR_ESTADO' THEN
            cambiar_estado(ses, 'CISTERNA', 'CISTERNA', 'PLACA_CISTERNA', p_clave, d.estado, 'ACTIVO,INACTIVO', p_msg);
        ELSE
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para CISTERNA: ' || p_accion || '.');
        END IF;
    END g_cisterna;

    PROCEDURE g_alerta (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_i     NUMBER := 0;
        v_id    VARCHAR2(30);
        v_total NUMBER := 0;
        v_msg1  VARCHAR2(400);
    BEGIN
        IF p_accion = 'CAMBIAR_ESTADO_LOTE' THEN
            -- v2 (24b): p_clave = ids separados por coma ('12,15,18'). Todo o nada: si una falla,
            -- guardar() deshace el SAVEPOINT completo y no cambia ninguna.
            IF p_clave IS NULL OR TRIM(p_clave) IS NULL THEN
                RAISE_APPLICATION_ERROR(-20112, 'No se indico ninguna alerta.');
            END IF;
            IF REGEXP_LIKE(p_clave, '[^0-9, ]') THEN
                RAISE_APPLICATION_ERROR(-20112, 'La lista de alertas debe ser de numeros separados por coma.');
            END IF;
            LOOP
                v_i  := v_i + 1;
                v_id := TRIM(REGEXP_SUBSTR(p_clave, '[^,]+', 1, v_i));
                EXIT WHEN v_id IS NULL;
                IF v_total >= 500 THEN
                    RAISE_APPLICATION_ERROR(-20112, 'Maximo 500 alertas por operacion.');
                END IF;
                cambiar_estado(ses, 'ALERTA', 'ALERTA', 'ID_ALERTA', v_id, d.estado, 'PENDIENTE,REVISADA,DESCARTADA', v_msg1);
                v_total := v_total + 1;
            END LOOP;
            IF v_total = 0 THEN
                RAISE_APPLICATION_ERROR(-20112, 'No se indico ninguna alerta.');
            END IF;
            p_msg := v_total || ' alerta(s) pasaron a ' || d.estado || '.';
            RETURN;
        END IF;
        IF p_accion <> 'CAMBIAR_ESTADO' THEN
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para ALERTA: ' || p_accion || '.');
        END IF;
        cambiar_estado(ses, 'ALERTA', 'ALERTA', 'ID_ALERTA', p_clave, d.estado, 'PENDIENTE,REVISADA,DESCARTADA', p_msg);
    END g_alerta;

    ----------------------------------------------------------------------
    -- GUARDAR: reglas (se cierra la abierta de la misma clave y se abre la nueva)
    ----------------------------------------------------------------------
    PROCEDURE g_regla_cupo (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_n      NUMBER;
        v_regla  NUMBER;
        v_id     NUMBER;
        v_nombre VARCHAR2(120);
    BEGIN
        IF p_accion = 'CERRAR_VIGENCIA' THEN
            cerrar_vigencia(ses, 'REGLA_CUPO', 'ID_REGLA_CUPO', p_clave, d.fecha_fin, p_msg);
            RETURN;
        ELSIF p_accion <> 'CREAR' THEN
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para REGLA_CUPO: ' || p_accion || '.');
        END IF;
        IF d.fecha_inicio IS NULL THEN oblig('FECHA_INICIO'); END IF;
        IF d.id_tipo_vehiculo IS NULL OR d.id_tipo_servicio IS NULL OR d.grupo IS NULL
           OR d.periodo_dias IS NULL OR d.cantidad_maxima IS NULL THEN
            oblig('ID_TIPO_VEHICULO, ID_TIPO_SERVICIO, GRUPO, PERIODO_DIAS y CANTIDAD_MAXIMA');
        END IF;
        IF d.cantidad_maxima <= 0 OR d.periodo_dias <= 0 THEN
            RAISE_APPLICATION_ERROR(-20122, 'Cantidad y periodo deben ser mayores que cero.');
        END IF;
        SELECT COUNT(*) INTO v_n FROM regla_cupo
         WHERE fecha_fin IS NULL AND id_tipo_vehiculo = d.id_tipo_vehiculo
           AND id_tipo_servicio = d.id_tipo_servicio AND grupo = d.grupo AND fecha_inicio >= d.fecha_inicio;
        IF v_n > 0 THEN
            RAISE_APPLICATION_ERROR(-20130, 'La nueva vigencia debe empezar despues del inicio de la regla abierta.');
        END IF;
        UPDATE regla_cupo SET fecha_fin = d.fecha_inicio - 1
         WHERE fecha_fin IS NULL AND id_tipo_vehiculo = d.id_tipo_vehiculo
           AND id_tipo_servicio = d.id_tipo_servicio AND grupo = d.grupo;
        v_nombre := NVL(d.nombre_regla, 'CUPO ' || d.grupo || ' VEH' || d.id_tipo_vehiculo || ' SERV' || d.id_tipo_servicio);
        INSERT INTO regla (nombre, descripcion) VALUES (v_nombre, d.descripcion) RETURNING id_regla INTO v_regla;
        INSERT INTO regla_cupo (id_regla, id_tipo_vehiculo, periodo_dias, cantidad_maxima, fecha_inicio, id_tipo_servicio, grupo)
        VALUES (v_regla, d.id_tipo_vehiculo, d.periodo_dias, d.cantidad_maxima, d.fecha_inicio, d.id_tipo_servicio, d.grupo)
        RETURNING id_regla_cupo INTO v_id;
        aud(ses.ci, 'INSERT', 'REGLA', TO_CHAR(v_regla),
            'CUPO=' || d.cantidad_maxima || ';PERIODO=' || d.periodo_dias || ';INICIO=' || TO_CHAR(d.fecha_inicio, 'YYYY-MM-DD'),
            NULL, v_regla);
        p_msg := 'Regla de cupo creada (vigente desde ' || TO_CHAR(d.fecha_inicio, 'YYYY-MM-DD') || '). La anterior de la misma clave se cerro automaticamente.';
    END g_regla_cupo;

    PROCEDURE g_regla_precio (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_n      NUMBER;
        v_regla  NUMBER;
        v_id     NUMBER;
        v_nombre VARCHAR2(120);
        v_comb   VARCHAR2(80);
    BEGIN
        IF p_accion = 'CERRAR_VIGENCIA' THEN
            cerrar_vigencia(ses, 'REGLA_PRECIO', 'ID_REGLA_PRECIO', p_clave, d.fecha_fin, p_msg);
            RETURN;
        ELSIF p_accion <> 'CREAR' THEN
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para REGLA_PRECIO: ' || p_accion || '.');
        END IF;
        IF d.fecha_inicio IS NULL THEN oblig('FECHA_INICIO'); END IF;
        IF d.id_combustible IS NULL OR d.precio_subvencionado IS NULL THEN oblig('ID_COMBUSTIBLE y PRECIO_SUBVENCIONADO'); END IF;
        IF d.precio_subvencionado < 0 THEN
            RAISE_APPLICATION_ERROR(-20122, 'El precio no puede ser negativo.');
        END IF;
        BEGIN
            SELECT tipo INTO v_comb FROM combustible WHERE id_combustible = d.id_combustible;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20121, 'El combustible no existe.');
        END;
        SELECT COUNT(*) INTO v_n FROM regla_precio
         WHERE fecha_fin IS NULL AND id_combustible = d.id_combustible AND fecha_inicio >= d.fecha_inicio;
        IF v_n > 0 THEN
            RAISE_APPLICATION_ERROR(-20130, 'La nueva vigencia debe empezar despues del inicio de la regla abierta.');
        END IF;
        UPDATE regla_precio SET fecha_fin = d.fecha_inicio - 1
         WHERE fecha_fin IS NULL AND id_combustible = d.id_combustible;
        v_nombre := NVL(d.nombre_regla, 'PRECIO ' || v_comb);
        INSERT INTO regla (nombre, descripcion) VALUES (v_nombre, d.descripcion) RETURNING id_regla INTO v_regla;
        INSERT INTO regla_precio (id_regla, id_combustible, precio_subvencionado, fecha_inicio)
        VALUES (v_regla, d.id_combustible, d.precio_subvencionado, d.fecha_inicio)
        RETURNING id_regla_precio INTO v_id;
        aud(ses.ci, 'INSERT', 'REGLA', TO_CHAR(v_regla),
            'COMBUSTIBLE=' || d.id_combustible || ';PRECIO=' || d.precio_subvencionado || ';INICIO=' || TO_CHAR(d.fecha_inicio, 'YYYY-MM-DD'),
            NULL, v_regla);
        p_msg := 'Precio subvencionado creado (vigente desde ' || TO_CHAR(d.fecha_inicio, 'YYYY-MM-DD') || '). El anterior se cerro automaticamente.';
    END g_regla_precio;

    PROCEDURE g_regla_bidon (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_n      NUMBER;
        v_regla  NUMBER;
        v_id     NUMBER;
        v_nombre VARCHAR2(120);
        v_ant    VARCHAR2(10);
        v_nuevo  VARCHAR2(10);
    BEGIN
        IF p_accion = 'CERRAR_VIGENCIA' THEN
            cerrar_vigencia(ses, 'REGLA_BIDON', 'ID_REGLA_BIDON', p_clave, d.fecha_fin, p_msg);
            RETURN;
        ELSIF p_accion = 'CAMBIAR_SUBVENCION' THEN
            -- v2 (24b): activa o desactiva la subvencion del bidon (solo ADMIN_SISTEMA: lo controla lista_escritura)
            v_nuevo := UPPER(TRIM(d.estado_subvencion));
            IF v_nuevo IS NULL OR v_nuevo NOT IN ('ACTIVA', 'INACTIVA') THEN
                RAISE_APPLICATION_ERROR(-20111, 'ESTADO_SUBVENCION debe ser ACTIVA o INACTIVA.');
            END IF;
            BEGIN
                SELECT id_regla, estado_subvencion INTO v_regla, v_ant
                  FROM regla_bidon WHERE id_regla_bidon = TO_NUMBER(p_clave);
            EXCEPTION WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20110, 'No existe la regla de bidon indicada.');
            END;
            IF v_ant = v_nuevo THEN
                RAISE_APPLICATION_ERROR(-20111, 'La subvencion de la regla ' || p_clave || ' ya esta ' || v_nuevo || '.');
            END IF;
            UPDATE regla_bidon SET estado_subvencion = v_nuevo WHERE id_regla_bidon = TO_NUMBER(p_clave);
            aud(ses.ci, 'UPDATE', 'REGLA', TO_CHAR(v_regla),
                'ESTADO_SUBVENCION=' || v_nuevo, 'ESTADO_SUBVENCION=' || v_ant, v_regla);
            p_msg := 'Subvencion del bidon (regla ' || p_clave || '): ' || v_ant || ' -> ' || v_nuevo || '.';
            RETURN;
        ELSIF p_accion <> 'CREAR' THEN
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para REGLA_BIDON: ' || p_accion || '.');
        END IF;
        IF d.fecha_inicio IS NULL THEN oblig('FECHA_INICIO'); END IF;
        IF d.periodo_dias IS NULL OR d.cantidad_tope IS NULL OR d.cantidad_subvencionada IS NULL THEN
            oblig('PERIODO_DIAS, CANTIDAD_TOPE y CANTIDAD_SUBVENCIONADA');
        END IF;
        IF d.periodo_dias <= 0 OR d.cantidad_subvencionada <= 0 OR d.cantidad_subvencionada > d.cantidad_tope THEN
            RAISE_APPLICATION_ERROR(-20122, 'La cantidad subvencionada debe ser mayor que cero y no superar el tope.');
        END IF;
        SELECT COUNT(*) INTO v_n FROM regla_bidon WHERE fecha_fin IS NULL AND fecha_inicio >= d.fecha_inicio;
        IF v_n > 0 THEN
            RAISE_APPLICATION_ERROR(-20130, 'La nueva vigencia debe empezar despues del inicio de la regla abierta.');
        END IF;
        UPDATE regla_bidon SET fecha_fin = d.fecha_inicio - 1 WHERE fecha_fin IS NULL;
        v_nombre := NVL(d.nombre_regla, 'BIDON');
        INSERT INTO regla (nombre, descripcion) VALUES (v_nombre, d.descripcion) RETURNING id_regla INTO v_regla;
        INSERT INTO regla_bidon (id_regla, periodo_dias, estado_subvencion, fecha_inicio, cantidad_tope, cantidad_subvencionada)
        VALUES (v_regla, d.periodo_dias, NVL(d.estado_subvencion, 'ACTIVA'), d.fecha_inicio, d.cantidad_tope, d.cantidad_subvencionada)
        RETURNING id_regla_bidon INTO v_id;
        aud(ses.ci, 'INSERT', 'REGLA', TO_CHAR(v_regla),
            'TOPE=' || d.cantidad_tope || ';SUBV=' || d.cantidad_subvencionada || ';INICIO=' || TO_CHAR(d.fecha_inicio, 'YYYY-MM-DD'),
            NULL, v_regla);
        p_msg := 'Regla de bidon creada (vigente desde ' || TO_CHAR(d.fecha_inicio, 'YYYY-MM-DD') || '). La anterior se cerro automaticamente.';
    END g_regla_bidon;

    PROCEDURE g_precio_diario (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_bs NUMBER;
        v_id NUMBER;
    BEGIN
        IF p_accion <> 'CREAR' THEN
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para PRECIO_DIARIO: ' || p_accion || '.');
        END IF;
        IF d.id_combustible IS NULL OR d.fecha IS NULL OR d.tipo_cambio IS NULL OR d.precio_usd IS NULL THEN
            oblig('ID_COMBUSTIBLE, FECHA, TIPO_CAMBIO_DOLAR y PRECIO_INTERNACIONAL_USD');
        END IF;
        IF d.tipo_cambio <= 0 OR d.precio_usd < 0 THEN
            RAISE_APPLICATION_ERROR(-20122, 'Tipo de cambio y precio deben ser valores validos.');
        END IF;
        v_bs := ROUND(d.precio_usd * d.tipo_cambio, 4);      -- el calculo lo hace la base de datos
        INSERT INTO precio_diario_referencia (id_combustible, fecha, tipo_cambio_dolar, precio_internacional_usd, precio_internacional_bs)
        VALUES (d.id_combustible, d.fecha, d.tipo_cambio, d.precio_usd, v_bs)
        RETURNING id_precio_diario INTO v_id;
        aud(ses.ci, 'INSERT', 'PRECIO_DIARIO', TO_CHAR(v_id),
            'COMBUSTIBLE=' || d.id_combustible || ';FECHA=' || TO_CHAR(d.fecha, 'YYYY-MM-DD') || ';BS=' || v_bs);
        p_msg := 'Precio internacional registrado: Bs ' || TO_CHAR(v_bs, 'FM999990.0000', 'NLS_NUMERIC_CHARACTERS=''.,''') || ' por unidad.';
    END g_precio_diario;

    PROCEDURE g_existencia_surtidor (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_cap NUMBER;
        v_n   NUMBER;
        v_id  NUMBER;
    BEGIN
        IF p_accion <> 'CREAR' THEN
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para EXISTENCIA_SURTIDOR: ' || p_accion || '.');
        END IF;
        IF d.id_surtidor IS NULL OR d.id_combustible IS NULL OR d.cantidad_disponible IS NULL THEN
            oblig('ID_SURTIDOR, ID_COMBUSTIBLE y CANTIDAD_DISPONIBLE');
        END IF;
        exigir_estacion(ses, estacion_de_surtidor(d.id_surtidor));
        SELECT COUNT(*) INTO v_n FROM dispensador WHERE id_surtidor = d.id_surtidor AND id_combustible = d.id_combustible;
        IF v_n = 0 THEN
            RAISE_APPLICATION_ERROR(-20121, 'El surtidor no tiene dispensador de ese combustible.');
        END IF;
        IF d.cantidad_disponible < 0 THEN
            RAISE_APPLICATION_ERROR(-20122, 'La cantidad no puede ser negativa.');
        END IF;
        SELECT capacidad_maxima INTO v_cap FROM surtidor WHERE id_surtidor = d.id_surtidor;
        IF v_cap IS NOT NULL AND d.cantidad_disponible > v_cap THEN
            RAISE_APPLICATION_ERROR(-20122, 'La medicion supera la capacidad maxima del surtidor.');
        END IF;
        INSERT INTO existencia_surtidor (id_surtidor, id_combustible, cantidad_disponible)
        VALUES (d.id_surtidor, d.id_combustible, d.cantidad_disponible)
        RETURNING id_existencia INTO v_id;
        aud(ses.ci, 'INSERT', 'EXISTENCIA_SURTIDOR', TO_CHAR(v_id),
            'SURTIDOR=' || d.id_surtidor || ';COMBUSTIBLE=' || d.id_combustible || ';CANTIDAD=' || d.cantidad_disponible);
        p_msg := 'Medicion de existencia registrada.';
    END g_existencia_surtidor;

    PROCEDURE g_existencia_planta (ses t_ses, p_accion VARCHAR2, p_clave VARCHAR2, d t_d, p_msg OUT VARCHAR2) IS
        v_cap NUMBER;
        v_id  NUMBER;
    BEGIN
        IF p_accion <> 'CREAR' THEN
            RAISE_APPLICATION_ERROR(-20113, 'Accion no permitida para EXISTENCIA_PLANTA: ' || p_accion || '.');
        END IF;
        IF d.id_planta IS NULL OR d.id_combustible IS NULL OR d.cantidad_disponible IS NULL THEN
            oblig('ID_PLANTA, ID_COMBUSTIBLE y CANTIDAD_DISPONIBLE');
        END IF;
        IF d.id_planta <> NVL(ses.id_planta, -1) THEN
            RAISE_APPLICATION_ERROR(-20102, 'Solo puede registrar existencias de su propia planta.');
        END IF;
        BEGIN
            SELECT capacidad_maxima INTO v_cap FROM planta_almacenamiento WHERE id_planta = d.id_planta;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20121, 'La planta no existe.');
        END;
        IF d.cantidad_disponible < 0 OR d.cantidad_disponible > v_cap THEN
            RAISE_APPLICATION_ERROR(-20122, 'La cantidad debe estar entre 0 y la capacidad maxima de la planta.');
        END IF;
        INSERT INTO existencia_planta (id_planta, id_combustible, cantidad_disponible)
        VALUES (d.id_planta, d.id_combustible, d.cantidad_disponible)
        RETURNING id_existencia_planta INTO v_id;
        aud(ses.ci, 'INSERT', 'EXISTENCIA_PLANTA', TO_CHAR(v_id),
            'PLANTA=' || d.id_planta || ';COMBUSTIBLE=' || d.id_combustible || ';CANTIDAD=' || d.cantidad_disponible);
        p_msg := 'Existencia de planta registrada.';
    END g_existencia_planta;

    ----------------------------------------------------------------------
    -- GUARDAR (punto de entrada)
    ----------------------------------------------------------------------
    PROCEDURE guardar (
        p_id_usuario IN  NUMBER,
        p_entidad    IN  VARCHAR2,
        p_accion     IN  VARCHAR2,
        p_clave      IN  VARCHAR2,
        p_datos      IN  VARCHAR2,
        p_estado     OUT VARCHAR2,
        p_mensaje    OUT VARCHAR2
    ) IS
        ses    t_ses;
        d      t_d;
        v_ent  VARCHAR2(40) := UPPER(TRIM(p_entidad));
        v_acc  VARCHAR2(30) := UPPER(TRIM(p_accion));
        v_msg  VARCHAR2(500);
    BEGIN
        p_estado  := 'ERROR';
        p_mensaje := NULL;
        SAVEPOINT sp_guardar;
        BEGIN
            ses := sesion(p_id_usuario);
            exigir(lista_escritura(ses.rol), v_ent, ses.rol, 'modificar');
            d := leer_datos(p_datos);

            IF    v_ent = 'PERSONA'             THEN g_persona(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'VEHICULO'            THEN g_vehiculo(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'RUAT'                THEN g_ruat(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'USUARIO'             THEN g_usuario(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'ESTACION'            THEN g_estacion(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'SURTIDOR'            THEN g_surtidor(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'DISPENSADOR'         THEN g_dispensador(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'PLANTA'              THEN g_planta(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'EMPRESA'             THEN g_empresa(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'CONDUCTOR'           THEN g_conductor(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'CISTERNA'            THEN g_cisterna(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'ALERTA'              THEN g_alerta(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'REGLA_CUPO'          THEN g_regla_cupo(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'REGLA_PRECIO'        THEN g_regla_precio(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'REGLA_BIDON'         THEN g_regla_bidon(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'PRECIO_DIARIO'       THEN g_precio_diario(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'EXISTENCIA_SURTIDOR' THEN g_existencia_surtidor(ses, v_acc, p_clave, d, v_msg);
            ELSIF v_ent = 'EXISTENCIA_PLANTA'   THEN g_existencia_planta(ses, v_acc, p_clave, d, v_msg);
            ELSE
                RAISE_APPLICATION_ERROR(-20103, 'Entidad desconocida: ' || v_ent || '.');
            END IF;

            p_estado  := 'OK';
            p_mensaje := v_msg;
        EXCEPTION WHEN OTHERS THEN
            ROLLBACK TO sp_guardar;
            p_estado  := 'ERROR';
            p_mensaje := limpiar_error(SQLCODE, SQLERRM);
        END;
    END guardar;

    ----------------------------------------------------------------------
    -- OPERACIONES: ventas
    ----------------------------------------------------------------------
    PROCEDURE exigir_dispensador_en_estacion (ses t_ses, p_id_dispensador NUMBER) IS
        v_est NUMBER;
    BEGIN
        BEGIN
            SELECT s.id_estacion INTO v_est
              FROM dispensador di JOIN surtidor s ON s.id_surtidor = di.id_surtidor
             WHERE di.id_dispensador = p_id_dispensador;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RETURN;     -- PKG_OPERACIONES informara que el dispensador no existe
        END;
        IF v_est <> NVL(ses.id_estacion, -1) THEN
            RAISE_APPLICATION_ERROR(-20102, 'El dispensador no pertenece a la estacion del usuario.');
        END IF;
    END exigir_dispensador_en_estacion;

    PROCEDURE registrar_venta (
        p_id_usuario     IN  NUMBER,
        p_id_dispensador IN  NUMBER,
        p_ci             IN  VARCHAR2,
        p_placa          IN  VARCHAR2,
        p_cantidad       IN  NUMBER,
        p_huella_ok      IN  NUMBER,
        p_fecha          IN  TIMESTAMP,
        p_estado         OUT VARCHAR2,
        p_mensaje        OUT VARCHAR2,
        p_id_venta_1     OUT NUMBER,
        p_id_venta_2     OUT NUMBER,
        p_alertas        OUT VARCHAR2
    ) IS
        ses     t_ses;
        v_max   NUMBER;
        v_placa VARCHAR2(20) := UPPER(TRIM(p_placa));
        v_ci    VARCHAR2(25) := TRIM(p_ci);
    BEGIN
        ses := sesion(p_id_usuario);
        exigir(lista_operaciones(ses.rol), 'REGISTRAR_VENTA', ses.rol, 'ejecutar');
        exigir_dispensador_en_estacion(ses, p_id_dispensador);

        SELECT NVL(MAX(id_alerta), 0) INTO v_max FROM alerta;

        PKG_OPERACIONES.registrar_venta(ses.id, p_id_dispensador, v_ci, v_placa, p_cantidad, p_huella_ok, p_fecha,
                                        p_estado, p_mensaje, p_id_venta_1, p_id_venta_2);

        SELECT LISTAGG(tipo_alerta, ',') WITHIN GROUP (ORDER BY id_alerta)
          INTO p_alertas
          FROM alerta
         WHERE id_alerta > v_max
           AND (id_venta IN (p_id_venta_1, p_id_venta_2) OR ci = v_ci OR placa_vehiculo = v_placa);
    END registrar_venta;

    PROCEDURE cotizar_venta (
        p_id_usuario     IN  NUMBER,
        p_id_dispensador IN  NUMBER,
        p_ci             IN  VARCHAR2,
        p_placa          IN  VARCHAR2,
        p_cantidad       IN  NUMBER,
        p_huella_ok      IN  NUMBER,
        p_estado         OUT VARCHAR2,
        p_mensaje        OUT VARCHAR2,
        p_cupo_disponible OUT NUMBER,
        p_cupo_asignado  OUT NUMBER,
        p_cant_aceptada  OUT NUMBER,
        p_tramos         OUT SYS_REFCURSOR
    ) IS
        ses        t_ses;
        v_v1       NUMBER;
        v_v2       NUMBER;
        v_placa    VARCHAR2(20) := UPPER(TRIM(p_placa));
        v_ci       VARCHAR2(25) := TRIM(p_ci);
        -- tramo 1 y 2
        v_t1_tipo  VARCHAR2(20);  v_t1_cant NUMBER;  v_t1_prec NUMBER;  v_t1_monto NUMBER;
        v_t2_tipo  VARCHAR2(20);  v_t2_cant NUMBER;  v_t2_prec NUMBER;  v_t2_monto NUMBER;
        v_regla_cupo NUMBER;
        v_fecha_v  TIMESTAMP;
        v_periodo  NUMBER;
        v_max      NUMBER;
        v_inicio   DATE;
        v_grupo    VARCHAR2(20);
        v_dia      DATE;
        v_desde    DATE;
        v_hasta    DATE;
        v_cons     NUMBER;
    BEGIN
        ses := sesion(p_id_usuario);
        exigir(lista_operaciones(ses.rol), 'COTIZAR_VENTA', ses.rol, 'ejecutar');
        exigir_dispensador_en_estacion(ses, p_id_dispensador);

        p_cupo_disponible := 0;  p_cupo_asignado := 0;  p_cant_aceptada := 0;

        SAVEPOINT sp_cotizar;
        BEGIN
            PKG_OPERACIONES.registrar_venta(ses.id, p_id_dispensador, v_ci, v_placa, p_cantidad, p_huella_ok, NULL,
                                            p_estado, p_mensaje, v_v1, v_v2);

            IF v_v1 IS NOT NULL THEN
                SELECT tipo_precio, cantidad, precio_unitario, monto_total, id_regla_cupo, fecha_hora
                  INTO v_t1_tipo, v_t1_cant, v_t1_prec, v_t1_monto, v_regla_cupo, v_fecha_v
                  FROM venta WHERE id_venta = v_v1;
                p_cant_aceptada := v_t1_cant;
            END IF;
            IF v_v2 IS NOT NULL THEN
                SELECT tipo_precio, cantidad, precio_unitario, monto_total
                  INTO v_t2_tipo, v_t2_cant, v_t2_prec, v_t2_monto
                  FROM venta WHERE id_venta = v_v2;
                p_cant_aceptada := p_cant_aceptada + v_t2_cant;
            END IF;

            -- Cupo antes de esta venta: cupo de la regla aplicada menos lo consumido en el bloque SIN contar esta venta
            IF v_regla_cupo IS NOT NULL THEN
                SELECT rc.periodo_dias, rc.cantidad_maxima, rc.fecha_inicio, rc.grupo
                  INTO v_periodo, v_max, v_inicio, v_grupo
                  FROM regla_cupo rc WHERE rc.id_regla_cupo = v_regla_cupo;
                v_dia   := TRUNC(CAST(v_fecha_v AS DATE));
                v_desde := v_inicio + FLOOR((v_dia - v_inicio) / v_periodo) * v_periodo;
                v_hasta := v_desde + v_periodo;
                SELECT NVL(SUM(v.cantidad), 0) INTO v_cons
                  FROM venta v
                  JOIN dispensador di ON di.id_dispensador = v.id_dispensador
                  JOIN combustible c  ON c.id_combustible  = di.id_combustible
                 WHERE v.ci_comprador = v_ci
                   AND v.tipo_precio  = 'SUBVENCIONADO'
                   AND c.grupo        = v_grupo
                   AND v.fecha_hora  >= CAST(v_desde AS TIMESTAMP)
                   AND v.fecha_hora   < CAST(v_hasta AS TIMESTAMP)
                   AND v.id_venta NOT IN (v_v1, NVL(v_v2, -1));
                p_cupo_asignado   := v_max;
                p_cupo_disponible := GREATEST(v_max - v_cons, 0);
            END IF;

            ROLLBACK TO sp_cotizar;      -- no se guarda nada (ni la venta, ni las alertas, ni la auditoria)
        EXCEPTION WHEN OTHERS THEN
            ROLLBACK TO sp_cotizar;
            RAISE;
        END;

        OPEN p_tramos FOR
            SELECT v_t1_tipo AS tipo_precio, v_t1_cant AS cantidad, v_t1_prec AS precio_unitario, v_t1_monto AS monto_total
              FROM dual WHERE v_t1_cant IS NOT NULL
            UNION ALL
            SELECT v_t2_tipo, v_t2_cant, v_t2_prec, v_t2_monto
              FROM dual WHERE v_t2_cant IS NOT NULL;
    END cotizar_venta;

    ----------------------------------------------------------------------
    -- OPERACIONES: despachos
    ----------------------------------------------------------------------
    PROCEDURE registrar_despacho (
        p_id_usuario     IN  NUMBER,
        p_id_planta      IN  NUMBER,
        p_placa_cisterna IN  VARCHAR2,
        p_id_surtidor    IN  NUMBER,
        p_id_combustible IN  NUMBER,
        p_cantidad       IN  NUMBER,
        p_fecha          IN  TIMESTAMP,
        p_estado         OUT VARCHAR2,
        p_mensaje        OUT VARCHAR2,
        p_id_despacho    OUT NUMBER
    ) IS
        ses t_ses;
    BEGIN
        ses := sesion(p_id_usuario);
        exigir(lista_operaciones(ses.rol), 'REGISTRAR_DESPACHO', ses.rol, 'ejecutar');
        IF p_id_planta IS NULL OR p_id_planta <> NVL(ses.id_planta, -1) THEN
            RAISE_APPLICATION_ERROR(-20102, 'La planta no corresponde a la asignada al usuario.');
        END IF;
        PKG_OPERACIONES.registrar_despacho(ses.id, p_id_planta, UPPER(TRIM(p_placa_cisterna)), p_id_surtidor,
                                           p_id_combustible, p_cantidad, p_fecha, p_estado, p_mensaje, p_id_despacho);
    END registrar_despacho;

    ----------------------------------------------------------------------
    -- CONSULTAR CUPO
    ----------------------------------------------------------------------
    PROCEDURE consultar_cupo (
        p_id_usuario IN  NUMBER,
        p_termino    IN  VARCHAR2,
        p_grupo      IN  VARCHAR2,
        p_persona    OUT SYS_REFCURSOR,
        p_vehiculos  OUT SYS_REFCURSOR,
        p_cupo       OUT SYS_REFCURSOR,
        p_bidon      OUT SYS_REFCURSOR,
        p_historial  OUT SYS_REFCURSOR
    ) IS
        ses       t_ses;
        v_term    VARCHAR2(200) := TRIM(p_termino);
        v_grupo   VARCHAR2(20)  := UPPER(NVL(TRIM(p_grupo), 'LIQUIDO'));
        v_ci      VARCHAR2(25);
        v_dia     DATE := TRUNC(CAST(LOCALTIMESTAMP AS DATE));
        -- cupo
        v_tiene   NUMBER;  v_id_regla NUMBER;  v_asig NUMBER;  v_periodo NUMBER;  v_cons NUMBER;  v_saldo NUMBER;
        v_desde   DATE;    v_hasta DATE;       v_placa_ref VARCHAR2(20);  v_tv VARCHAR2(100);  v_ts VARCHAR2(100);
        -- bidon
        v_hay_b   NUMBER;  v_b_tope NUMBER;  v_b_rest NUMBER;  v_b_subv NUMBER;  v_b_desde DATE;  v_b_hasta DATE;
    BEGIN
        ses := sesion(p_id_usuario);
        exigir(lista_operaciones(ses.rol), 'CONSULTAR_CUPO', ses.rol, 'ejecutar');
        IF v_grupo NOT IN ('LIQUIDO', 'GAS') THEN
            RAISE_APPLICATION_ERROR(-20122, 'Grupo invalido: use LIQUIDO o GAS.');
        END IF;

        -- 1. Buscar a la persona: por placa, por CI o por nombre
        IF v_term IS NOT NULL THEN
            BEGIN
                SELECT ci INTO v_ci FROM vehiculo WHERE placa_vehiculo = UPPER(v_term);
            EXCEPTION WHEN NO_DATA_FOUND THEN
                BEGIN
                    SELECT ci INTO v_ci FROM persona WHERE ci = v_term;
                EXCEPTION WHEN NO_DATA_FOUND THEN
                    BEGIN
                        SELECT ci INTO v_ci FROM persona
                         WHERE LOWER(nombre || ' ' || apellido) LIKE '%' || LOWER(v_term) || '%'
                         ORDER BY ci FETCH FIRST 1 ROW ONLY;
                    EXCEPTION WHEN NO_DATA_FOUND THEN
                        v_ci := NULL;
                    END;
                END;
            END;
        END IF;

        IF v_ci IS NULL THEN
            OPEN p_persona   FOR SELECT ci, nombre, apellido, telefono, correo, estado FROM persona WHERE 1 = 0;
            OPEN p_vehiculos FOR SELECT placa_vehiculo AS placa FROM vehiculo WHERE 1 = 0;
            OPEN p_cupo      FOR SELECT 0 AS tiene_regla FROM dual WHERE 1 = 0;
            OPEN p_bidon     FOR SELECT 0 AS tope FROM dual WHERE 1 = 0;
            OPEN p_historial FOR SELECT fecha_hora FROM venta WHERE 1 = 0;
            RETURN;
        END IF;

        -- 2. Cupo y bidon (misma logica que registrar_venta)
        PKG_OPERACIONES.cupo_persona(v_ci, v_grupo, v_dia, v_tiene, v_id_regla, v_asig, v_periodo, v_cons, v_saldo,
                                     v_desde, v_hasta, v_placa_ref, v_tv, v_ts);
        PKG_OPERACIONES.bidon_persona(v_ci, v_dia, v_hay_b, v_b_tope, v_b_rest, v_b_subv, v_b_desde, v_b_hasta);

        OPEN p_persona FOR
            SELECT ci, nombre, apellido, telefono, correo, estado FROM persona WHERE ci = v_ci;

        OPEN p_vehiculos FOR
            SELECT ve.placa_vehiculo AS placa, tv.nombre AS tipo_vehiculo, r.capacidad_tanque,
                   ts.nombre AS tipo_servicio, c.tipo AS combustible, ve.estado,
                   CASE WHEN ve.placa_vehiculo = v_placa_ref THEN 1 ELSE 0 END AS es_referencia
              FROM vehiculo ve
              JOIN tipo_vehiculo tv      ON tv.id_tipo_vehiculo = ve.id_tipo_vehiculo
              LEFT JOIN ruat r           ON r.placa_vehiculo = ve.placa_vehiculo
              LEFT JOIN tipo_servicio ts ON ts.id_tipo_servicio = r.id_tipo_servicio
              LEFT JOIN combustible c    ON c.id_combustible = r.id_combustible
             WHERE ve.ci = v_ci
             ORDER BY ve.placa_vehiculo;

        OPEN p_cupo FOR
            SELECT v_tiene AS tiene_regla, v_grupo AS grupo, v_id_regla AS id_regla_cupo, v_asig AS cupo_asignado,
                   v_periodo AS periodo_dias, v_cons AS consumido, v_saldo AS saldo,
                   v_desde AS bloque_desde, v_hasta AS bloque_hasta, v_placa_ref AS placa_referencia,
                   v_tv AS tipo_vehiculo, v_ts AS tipo_servicio
              FROM dual;

        OPEN p_bidon FOR
            SELECT v_b_tope AS tope, v_b_rest AS restante, v_b_subv AS subvencionado_restante,
                   v_b_desde AS bloque_desde, v_b_hasta AS bloque_hasta
              FROM dual WHERE v_hay_b = 1;

        OPEN p_historial FOR
            SELECT * FROM (
                SELECT v.fecha_hora, e.nombre AS estacion, v.cantidad, v.tipo_precio, v.monto_total
                  FROM venta v
                  JOIN dispensador di      ON di.id_dispensador = v.id_dispensador
                  JOIN surtidor s          ON s.id_surtidor     = di.id_surtidor
                  JOIN estacion_servicio e ON e.id_estacion     = s.id_estacion
                 WHERE v.ci_comprador = v_ci
                 ORDER BY v.fecha_hora DESC)
             WHERE ROWNUM <= 60;
    END consultar_cupo;

END PKG_API;
/

SHOW ERRORS PACKAGE PKG_API
SHOW ERRORS PACKAGE BODY PKG_API

-- Debe devolver 2 filas con STATUS = VALID (PACKAGE y PACKAGE BODY)
SELECT OBJECT_NAME, OBJECT_TYPE, STATUS
  FROM USER_OBJECTS
 WHERE OBJECT_NAME = 'PKG_API'
 ORDER BY OBJECT_TYPE;
