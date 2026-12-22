-- 29_PKG_OPERACIONES_v3.sql (2026-12-20): 24a + REGLA NUEVA: combustible del dispensador debe coincidir (familia) con el del vehiculo en RUAT.
-- Una venta de gasolina o GNV a un vehiculo registrado con DIESEL (o cualquier otra combinacion) se RECHAZA y deja la alerta COMBUSTIBLE_NO_COINCIDE.
-- ESTADO: NO se pudo ejecutar al generarlo (no hay Oracle en el entorno de trabajo).
-- ============================================================================
-- 29_PKG_OPERACIONES_v3.sql (version de 04_Paquete_Operaciones.sql con la regla del tanque)
-- CAMBIO v2 (2026-12-19): una venta con cantidad MAYOR que la capacidad del tanque
-- (RUAT) se RECHAZA (p_estado='RECHAZADA', no se guarda venta) y deja la alerta
-- CARGA_EXCEDE_TANQUE anclada a la placa. Antes se vendia y se dejaba la alerta.
-- Los datos ya cargados no cambian. Es un reemplazo completo (CREATE OR REPLACE).
-- Paquete PKG_OPERACIONES (registrar_venta, registrar_despacho; ahora reciben
-- p_id_usuario como primer parametro) y
-- disparadores de auditoria de VENTA y DESPACHO.
--
-- Ejecutar DESPUES de 01 y 03 (necesita las tablas y los datos minimos).
-- Ejecutar con F5 (Run Script) en SQL Developer. Si hay errores de
-- compilacion: SHOW ERRORS PACKAGE BODY PKG_OPERACIONES
--
-- NOTA IMPORTANTE: este codigo fue escrito y revisado a mano, pero NO se
-- pudo compilar ni ejecutar en Oracle al momento de generarlo. El resultado
-- real de la compilacion y de 05_Pruebas_Procedimientos.sql debe revisarse.
--
-- COMO SE USAN
--   * Los procedimientos NO hacen COMMIT ni ROLLBACK: la aplicacion decide.
--     Si hay un rechazo de negocio (p_estado = 'RECHAZADA'), la alerta o el
--     registro de auditoria quedan en la transaccion: hay que hacer COMMIT
--     para conservarlos.
--   * Un dato de entrada invalido (cantidad <= 0, dispensador inexistente...)
--     produce un error ORA-20xxx y no registra nada.
--   * Un rechazo de negocio (bidon sin regla, GNV en bidon, tope de bidon
--     agotado, capacidad del surtidor superada) NO es un error: devuelve
--     p_estado = 'RECHAZADA' y deja una alerta o auditoria.
--
-- CODIGOS DE ERROR
--   -20001 cantidad o huella invalida     -20002 dispensador inexistente
--   -20003 dispensador no activo          -20004 persona inexistente
--   -20005 vehiculo inexistente           -20010 no hay precio internacional
--   -20021 cantidad de despacho invalida  -20022 planta/surtidor/combustible invalido
--   -20023 combustible LIQUIDO sin cisterna  -20024 cisterna inexistente
--   -20006 usuario no indicado            -20007 usuario inexistente o no activo
--
-- QUIEN OPERA (p_id_usuario)
--   Ambos procedimientos reciben el ID del usuario que registra la operacion y
--   lo guardan en VENTA.ID_USUARIO / DESPACHO.ID_USUARIO. Aqui solo se exige
--   que exista y este ACTIVO. El ROL y la ASIGNACION (su estacion o su planta)
--   los valida PKG_API, que es el unico paquete que usa la aplicacion.
--
-- SIGNIFICADO DE LOS RESULTADOS (p_estado)
--   'OK'        se vendio / despacho todo lo pedido
--   'PARCIAL'   se vendio solo una parte (se rechazo el excedente del bidon)
--   'RECHAZADA' no se registro la venta o el despacho
--
-- ALERTAS QUE GENERA registrar_venta (tabla ALERTA, una sola ancla por fila)
--   SIN_HUELLA .............. ancla ID_VENTA (huella no verificada, se vende a precio internacional)
--   COMPRADOR_NO_PROPIETARIO  ancla ID_VENTA (quien compra no es el dueno registrado del vehiculo)
--   CARGA_EXCEDE_TANQUE ..... ancla ID_VENTA (cantidad mayor que la capacidad del tanque en RUAT)
--   PROPIETARIO_NO_COINCIDE . ancla PLACA_VEHICULO (VEHICULO.CI distinto de RUAT.CI_PROPIETARIO)
--   COMPRAS_SIMULTANEAS ..... ancla CI (misma persona en otro dispensador en +-5 minutos)
--   BIDON_TOPE_EXCEDIDO ..... ancla CI (se pidio mas que el tope de bidon del periodo)
--   BIDON_NO_PERMITIDO ...... ancla CI (sin regla de bidon vigente, o GNV en bidon)
--   COMBUSTIBLE_NO_COINCIDE . ancla PLACA_VEHICULO (el dispensador entrega una familia de combustible distinta a la del RUAT; la venta se RECHAZA)
--
-- NOTA SOBRE LA CAPACIDAD DEL SURTIDOR
--   La existencia estimada se calcula por surtidor Y combustible:
--   ultima medicion + despachos posteriores - ventas posteriores.
-- ============================================================================

CREATE OR REPLACE PACKAGE PKG_OPERACIONES AS

    PROCEDURE registrar_venta (
        p_id_usuario     IN  NUMBER,     -- usuario que registra la venta
        p_id_dispensador IN  NUMBER,
        p_ci_comprador   IN  VARCHAR2,
        p_placa          IN  VARCHAR2,   -- NULL = venta en bidon
        p_cantidad       IN  NUMBER,
        p_huella_ok      IN  NUMBER,     -- 1 = huella verificada, 0 = no
        p_fecha_hora     IN  TIMESTAMP,  -- NULL = ahora
        p_estado         OUT VARCHAR2,
        p_mensaje        OUT VARCHAR2,
        p_id_venta_1     OUT NUMBER,
        p_id_venta_2     OUT NUMBER
    );

    PROCEDURE registrar_despacho (
        p_id_usuario     IN  NUMBER,     -- usuario que registra el despacho
        p_id_planta      IN  NUMBER,
        p_placa_cisterna IN  VARCHAR2,   -- NULL = gasoducto (solo GAS)
        p_id_surtidor    IN  NUMBER,
        p_id_combustible IN  NUMBER,
        p_cantidad       IN  NUMBER,
        p_fecha_hora     IN  TIMESTAMP,  -- NULL = ahora
        p_estado         OUT VARCHAR2,
        p_mensaje        OUT VARCHAR2,
        p_id_despacho    OUT NUMBER
    );

    -- Consultas que usa PKG_API (misma logica que registrar_venta, sin registrar nada)

    -- Cupo subvencionado de una persona en un grupo (LIQUIDO / GAS) para un dia.
    -- p_tiene_regla = 1 si hay vehiculo de referencia y regla de cupo vigente.
    PROCEDURE cupo_persona (
        p_ci             IN  VARCHAR2,
        p_grupo          IN  VARCHAR2,
        p_dia            IN  DATE,
        p_tiene_regla    OUT NUMBER,
        p_id_regla_cupo  OUT NUMBER,
        p_cupo_asignado  OUT NUMBER,
        p_periodo_dias   OUT NUMBER,
        p_consumido      OUT NUMBER,
        p_saldo          OUT NUMBER,
        p_bloque_desde   OUT DATE,
        p_bloque_hasta   OUT DATE,
        p_placa_ref      OUT VARCHAR2,
        p_tipo_vehiculo  OUT VARCHAR2,
        p_tipo_servicio  OUT VARCHAR2
    );

    -- Estado del bidon de una persona en el bloque vigente (p_hay_regla = 0 si no hay regla).
    PROCEDURE bidon_persona (
        p_ci             IN  VARCHAR2,
        p_dia            IN  DATE,
        p_hay_regla      OUT NUMBER,
        p_tope           OUT NUMBER,
        p_restante       OUT NUMBER,
        p_subv_restante  OUT NUMBER,
        p_bloque_desde   OUT DATE,
        p_bloque_hasta   OUT DATE
    );

    -- Existencia estimada de un surtidor y combustible a una fecha:
    -- ultima medicion + despachos posteriores - ventas posteriores.
    FUNCTION existencia_estimada (
        p_id_surtidor    IN NUMBER,
        p_id_combustible IN NUMBER,
        p_fecha          IN TIMESTAMP
    ) RETURN NUMBER;

END PKG_OPERACIONES;
/

CREATE OR REPLACE PACKAGE BODY PKG_OPERACIONES AS

    c_minutos_simultaneo CONSTANT NUMBER := 5;

    ----------------------------------------------------------------------
    -- Auxiliares privadas
    ----------------------------------------------------------------------

    -- Primer dia del bloque que contiene a p_dia (bloques fijos desde p_inicio)
    FUNCTION inicio_bloque (p_inicio DATE, p_periodo NUMBER, p_dia DATE) RETURN DATE IS
    BEGIN
        RETURN p_inicio + FLOOR((p_dia - p_inicio) / p_periodo) * p_periodo;
    END inicio_bloque;

    -- Suma de ventas SUBVENCIONADAS de una persona en un grupo y rango [desde, hasta)
    FUNCTION consumo_subvencionado (p_ci VARCHAR2, p_grupo VARCHAR2, p_desde DATE, p_hasta DATE)
        RETURN NUMBER IS
        r_total NUMBER;
    BEGIN
        SELECT NVL(SUM(v.cantidad), 0)
          INTO r_total
          FROM venta v
          JOIN dispensador d ON d.id_dispensador = v.id_dispensador
          JOIN combustible c ON c.id_combustible = d.id_combustible
         WHERE v.ci_comprador = p_ci
           AND v.tipo_precio  = 'SUBVENCIONADO'
           AND c.grupo        = p_grupo
           AND v.fecha_hora  >= CAST(p_desde AS TIMESTAMP)
           AND v.fecha_hora   < CAST(p_hasta AS TIMESTAMP);
        RETURN r_total;
    END consumo_subvencionado;

    -- Suma de ventas en bidon de una persona en [desde, hasta). Si p_solo_subv = 1, solo las subvencionadas.
    FUNCTION consumo_bidon (p_ci VARCHAR2, p_desde DATE, p_hasta DATE, p_solo_subv NUMBER)
        RETURN NUMBER IS
        r_total NUMBER;
    BEGIN
        SELECT NVL(SUM(v.cantidad), 0)
          INTO r_total
          FROM venta v
         WHERE v.ci_comprador   = p_ci
           AND v.id_regla_bidon IS NOT NULL
           AND (p_solo_subv = 0 OR v.tipo_precio = 'SUBVENCIONADO')
           AND v.fecha_hora    >= CAST(p_desde AS TIMESTAMP)
           AND v.fecha_hora     < CAST(p_hasta AS TIMESTAMP);
        RETURN r_total;
    END consumo_bidon;

    -- El usuario que opera debe existir y estar ACTIVO
    PROCEDURE validar_usuario (p_id_usuario NUMBER) IS
        v_estado VARCHAR2(20);
    BEGIN
        IF p_id_usuario IS NULL THEN
            RAISE_APPLICATION_ERROR(-20006, 'Debe indicar el usuario que registra la operacion.');
        END IF;
        BEGIN
            SELECT estado INTO v_estado FROM usuario_sistema WHERE id_usuario = p_id_usuario;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20007, 'El usuario no existe o no esta activo.');
        END;
        IF v_estado <> 'ACTIVO' THEN
            RAISE_APPLICATION_ERROR(-20007, 'El usuario no existe o no esta activo.');
        END IF;
    END validar_usuario;

    PROCEDURE crear_alerta (p_tipo VARCHAR2, p_descripcion VARCHAR2, p_fecha TIMESTAMP,
                            p_placa VARCHAR2, p_id_venta NUMBER, p_ci VARCHAR2) IS
    BEGIN
        INSERT INTO alerta (placa_vehiculo, id_venta, tipo_alerta, descripcion, fecha_hora, ci)
        VALUES (p_placa, p_id_venta, p_tipo, SUBSTR(p_descripcion, 1, 400), p_fecha, p_ci);
    END crear_alerta;

    ----------------------------------------------------------------------
    -- cupo_persona / bidon_persona / existencia_estimada (para PKG_API)
    ----------------------------------------------------------------------
    PROCEDURE cupo_persona (
        p_ci             IN  VARCHAR2,
        p_grupo          IN  VARCHAR2,
        p_dia            IN  DATE,
        p_tiene_regla    OUT NUMBER,
        p_id_regla_cupo  OUT NUMBER,
        p_cupo_asignado  OUT NUMBER,
        p_periodo_dias   OUT NUMBER,
        p_consumido      OUT NUMBER,
        p_saldo          OUT NUMBER,
        p_bloque_desde   OUT DATE,
        p_bloque_hasta   OUT DATE,
        p_placa_ref      OUT VARCHAR2,
        p_tipo_vehiculo  OUT VARCHAR2,
        p_tipo_servicio  OUT VARCHAR2
    ) IS
        v_tv       NUMBER;
        v_ts       NUMBER;
        v_inicio   DATE;
        v_dia      DATE := TRUNC(p_dia);
    BEGIN
        p_tiene_regla := 0;  p_id_regla_cupo := NULL;  p_cupo_asignado := 0;  p_periodo_dias := NULL;
        p_consumido := 0;  p_saldo := 0;  p_bloque_desde := NULL;  p_bloque_hasta := NULL;
        p_placa_ref := NULL;  p_tipo_vehiculo := NULL;  p_tipo_servicio := NULL;

        BEGIN
            SELECT ve.placa_vehiculo, ve.id_tipo_vehiculo, r.id_tipo_servicio
              INTO p_placa_ref, v_tv, v_ts
              FROM ruat r
              JOIN vehiculo ve   ON ve.placa_vehiculo = r.placa_vehiculo
              JOIN combustible c ON c.id_combustible  = r.id_combustible
             WHERE r.ci_propietario = p_ci
               AND ve.ci            = p_ci
               AND ve.estado        = 'ACTIVO'
               AND c.grupo          = p_grupo
             ORDER BY r.capacidad_tanque DESC, r.placa_vehiculo
             FETCH FIRST 1 ROW ONLY;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RETURN;     -- sin vehiculo de referencia
        END;

        SELECT tv.nombre, ts.nombre
          INTO p_tipo_vehiculo, p_tipo_servicio
          FROM tipo_vehiculo tv, tipo_servicio ts
         WHERE tv.id_tipo_vehiculo = v_tv AND ts.id_tipo_servicio = v_ts;

        BEGIN
            SELECT id_regla_cupo, periodo_dias, cantidad_maxima, fecha_inicio
              INTO p_id_regla_cupo, p_periodo_dias, p_cupo_asignado, v_inicio
              FROM regla_cupo
             WHERE id_tipo_vehiculo = v_tv
               AND id_tipo_servicio = v_ts
               AND grupo            = p_grupo
               AND fecha_inicio    <= v_dia
               AND (fecha_fin IS NULL OR fecha_fin >= v_dia)
             ORDER BY fecha_inicio DESC
             FETCH FIRST 1 ROW ONLY;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            p_id_regla_cupo := NULL;  p_cupo_asignado := 0;
            RETURN;     -- hay vehiculo pero no regla vigente
        END;

        p_tiene_regla  := 1;
        p_bloque_desde := inicio_bloque(v_inicio, p_periodo_dias, v_dia);
        p_bloque_hasta := p_bloque_desde + p_periodo_dias;
        p_consumido    := consumo_subvencionado(p_ci, p_grupo, p_bloque_desde, p_bloque_hasta);
        p_saldo        := GREATEST(p_cupo_asignado - p_consumido, 0);
    END cupo_persona;

    PROCEDURE bidon_persona (
        p_ci             IN  VARCHAR2,
        p_dia            IN  DATE,
        p_hay_regla      OUT NUMBER,
        p_tope           OUT NUMBER,
        p_restante       OUT NUMBER,
        p_subv_restante  OUT NUMBER,
        p_bloque_desde   OUT DATE,
        p_bloque_hasta   OUT DATE
    ) IS
        v_dia      DATE := TRUNC(p_dia);
        v_periodo  NUMBER;
        v_estado   VARCHAR2(10);
        v_inicio   DATE;
        v_subv     NUMBER;
    BEGIN
        p_hay_regla := 0;  p_tope := 0;  p_restante := 0;  p_subv_restante := 0;
        p_bloque_desde := NULL;  p_bloque_hasta := NULL;
        BEGIN
            SELECT periodo_dias, estado_subvencion, fecha_inicio, cantidad_tope, cantidad_subvencionada
              INTO v_periodo, v_estado, v_inicio, p_tope, v_subv
              FROM regla_bidon
             WHERE fecha_inicio <= v_dia
               AND (fecha_fin IS NULL OR fecha_fin >= v_dia)
             ORDER BY fecha_inicio DESC
             FETCH FIRST 1 ROW ONLY;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RETURN;
        END;
        p_hay_regla    := 1;
        p_bloque_desde := inicio_bloque(v_inicio, v_periodo, v_dia);
        p_bloque_hasta := p_bloque_desde + v_periodo;
        p_restante     := GREATEST(p_tope - consumo_bidon(p_ci, p_bloque_desde, p_bloque_hasta, 0), 0);
        IF v_estado = 'ACTIVA' THEN
            p_subv_restante := GREATEST(v_subv - consumo_bidon(p_ci, p_bloque_desde, p_bloque_hasta, 1), 0);
        END IF;
    END bidon_persona;

    FUNCTION existencia_estimada (
        p_id_surtidor    IN NUMBER,
        p_id_combustible IN NUMBER,
        p_fecha          IN TIMESTAMP
    ) RETURN NUMBER IS
        v_med_cant    NUMBER;
        v_med_fecha   TIMESTAMP;
        v_despachado  NUMBER;
        v_vendido     NUMBER;
    BEGIN
        BEGIN
            SELECT cantidad_disponible, fecha_actualizacion
              INTO v_med_cant, v_med_fecha
              FROM existencia_surtidor
             WHERE id_surtidor = p_id_surtidor
               AND id_combustible = p_id_combustible
               AND fecha_actualizacion <= p_fecha
             ORDER BY fecha_actualizacion DESC
             FETCH FIRST 1 ROW ONLY;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            v_med_cant  := 0;
            v_med_fecha := TIMESTAMP '1900-01-01 00:00:00';
        END;

        SELECT NVL(SUM(cantidad), 0) INTO v_despachado
          FROM despacho
         WHERE id_surtidor = p_id_surtidor
           AND id_combustible = p_id_combustible
           AND estado = 'REGISTRADO'
           AND fecha_hora > v_med_fecha
           AND fecha_hora <= p_fecha;

        SELECT NVL(SUM(v.cantidad), 0) INTO v_vendido
          FROM venta v
          JOIN dispensador d ON d.id_dispensador = v.id_dispensador
         WHERE d.id_surtidor = p_id_surtidor
           AND d.id_combustible = p_id_combustible
           AND v.fecha_hora > v_med_fecha
           AND v.fecha_hora <= p_fecha;

        RETURN v_med_cant + v_despachado - v_vendido;
    END existencia_estimada;

    ----------------------------------------------------------------------
    -- registrar_venta
    ----------------------------------------------------------------------
    PROCEDURE registrar_venta (
        p_id_usuario     IN  NUMBER,
        p_id_dispensador IN  NUMBER,
        p_ci_comprador   IN  VARCHAR2,
        p_placa          IN  VARCHAR2,
        p_cantidad       IN  NUMBER,
        p_huella_ok      IN  NUMBER,
        p_fecha_hora     IN  TIMESTAMP,
        p_estado         OUT VARCHAR2,
        p_mensaje        OUT VARCHAR2,
        p_id_venta_1     OUT NUMBER,
        p_id_venta_2     OUT NUMBER
    ) IS
        v_fecha          TIMESTAMP;
        v_dia            DATE;
        v_es_bidon       BOOLEAN := (p_placa IS NULL);
        v_id_comb        NUMBER;
        v_grupo          VARCHAR2(20);
        v_disp_estado    VARCHAR2(20);
        v_n              NUMBER;
        v_dueno          VARCHAR2(25);
        v_ci_ruat        VARCHAR2(25);
        v_tanque         NUMBER;
        v_comb_ruat      NUMBER;          -- combustible con que esta registrado el vehiculo (RUAT)
        v_fam_ruat       VARCHAR2(20);
        v_fam_disp       VARCHAR2(20);
        v_nom_ruat       VARCHAR2(80);
        v_nom_disp       VARCHAR2(80);

        v_alerta_prop    BOOLEAN := FALSE;
        v_alerta_comp    BOOLEAN := FALSE;
        v_alerta_carga   BOOLEAN := FALSE;
        v_alerta_huella  BOOLEAN := FALSE;
        v_alerta_tope    BOOLEAN := FALSE;
        v_alerta_simul   BOOLEAN := FALSE;

        -- bidon
        v_id_bidon       NUMBER;
        v_b_periodo      NUMBER;
        v_b_estado       VARCHAR2(10);
        v_b_inicio       DATE;
        v_b_tope         NUMBER;
        v_b_subv         NUMBER;
        v_b_desde        DATE;
        v_b_hasta        DATE;
        v_b_rest         NUMBER;
        v_limite_bidon   NUMBER;

        v_acept          NUMBER;
        v_rechaz         NUMBER := 0;

        -- precios y cupo
        v_sub_aplica     BOOLEAN := TRUE;
        v_id_regla_precio NUMBER;
        v_precio_subv    NUMBER;
        v_tv             NUMBER;
        v_ts             NUMBER;
        v_id_regla_cupo  NUMBER;
        v_c_periodo      NUMBER;
        v_c_max          NUMBER;
        v_c_inicio       DATE;
        v_c_desde        DATE;
        v_c_hasta        DATE;
        v_c_rest         NUMBER;
        v_q_subv         NUMBER := 0;
        v_q_int          NUMBER := 0;
        v_id_pd          NUMBER;
        v_precio_int     NUMBER;
        v_id_int         NUMBER;
        v_texto          VARCHAR2(400);
    BEGIN
        p_estado := NULL;  p_mensaje := NULL;  p_id_venta_1 := NULL;  p_id_venta_2 := NULL;

        -- 1. Validar datos de entrada -------------------------------------
        validar_usuario(p_id_usuario);
        IF p_cantidad IS NULL OR p_cantidad <= 0 THEN
            RAISE_APPLICATION_ERROR(-20001, 'La cantidad debe ser mayor que cero.');
        END IF;
        IF p_huella_ok IS NULL OR p_huella_ok NOT IN (0, 1) THEN
            RAISE_APPLICATION_ERROR(-20001, 'p_huella_ok debe ser 0 o 1.');
        END IF;

        IF p_fecha_hora IS NULL THEN
            v_fecha := LOCALTIMESTAMP;
        ELSE
            v_fecha := p_fecha_hora;
        END IF;
        v_dia := TRUNC(CAST(v_fecha AS DATE));

        BEGIN
            SELECT d.id_combustible, d.estado, c.grupo
              INTO v_id_comb, v_disp_estado, v_grupo
              FROM dispensador d
              JOIN combustible c ON c.id_combustible = d.id_combustible
             WHERE d.id_dispensador = p_id_dispensador;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20002, 'El dispensador no existe.');
        END;
        IF v_disp_estado <> 'ACTIVO' THEN
            RAISE_APPLICATION_ERROR(-20003, 'El dispensador no esta activo.');
        END IF;

        SELECT COUNT(*) INTO v_n FROM persona WHERE ci = p_ci_comprador;
        IF v_n = 0 THEN
            RAISE_APPLICATION_ERROR(-20004, 'La persona compradora no existe.');
        END IF;

        -- 2. Datos propios de una venta con vehiculo -----------------------
        IF NOT v_es_bidon THEN
            BEGIN
                SELECT ci INTO v_dueno FROM vehiculo WHERE placa_vehiculo = p_placa;
            EXCEPTION WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20005, 'El vehiculo no existe.');
            END;
            BEGIN
                SELECT ci_propietario, capacidad_tanque, id_combustible
                  INTO v_ci_ruat, v_tanque, v_comb_ruat
                  FROM ruat WHERE placa_vehiculo = p_placa;
            EXCEPTION WHEN NO_DATA_FOUND THEN
                v_ci_ruat := NULL;  v_tanque := NULL;  v_comb_ruat := NULL;
            END;
            -- REGLA NUEVA (29): el combustible del dispensador debe ser de la misma familia que el del
            -- vehiculo en RUAT (GASOLINA / DIESEL / GNV). Un auto diesel no puede cargar gasolina ni gas.
            -- Dentro de la gasolina (normal, especial, premium) no se rechaza.
            IF v_comb_ruat IS NOT NULL THEN
                SELECT familia, tipo INTO v_fam_ruat, v_nom_ruat FROM combustible WHERE id_combustible = v_comb_ruat;
                SELECT familia, tipo INTO v_fam_disp, v_nom_disp FROM combustible WHERE id_combustible = v_id_comb;
                IF v_fam_ruat <> v_fam_disp THEN
                    crear_alerta('COMBUSTIBLE_NO_COINCIDE',
                                 'Vehiculo registrado con ' || v_nom_ruat || ' intento cargar ' || v_nom_disp || '. Venta rechazada.',
                                 v_fecha, p_placa, NULL, NULL);
                    p_estado  := 'RECHAZADA';
                    p_mensaje := 'COMBUSTIBLE_NO_COINCIDE: El vehiculo esta registrado con ' || v_nom_ruat
                                 || ' y el dispensador entrega ' || v_nom_disp || '. La venta no se puede realizar.';
                    RETURN;
                END IF;
            END IF;
            v_alerta_prop  := (v_ci_ruat IS NOT NULL AND v_ci_ruat <> v_dueno);
            v_alerta_comp  := (v_dueno <> p_ci_comprador);
            v_alerta_carga := (v_tanque IS NOT NULL AND p_cantidad > v_tanque);
            -- REGLA NUEVA (24a): una carga mayor que el tanque RUAT es fisicamente imposible.
            -- No se guarda la venta: se rechaza y queda la alerta anclada a la placa.
            IF v_alerta_carga THEN
                crear_alerta('CARGA_EXCEDE_TANQUE',
                             'Cantidad ' || p_cantidad || ' ' || CASE v_grupo WHEN 'GAS' THEN 'm3' ELSE 'L' END
                             || ' mayor que la capacidad del tanque (' || v_tanque || '). Venta rechazada.',
                             v_fecha, p_placa, NULL, NULL);
                p_estado  := 'RECHAZADA';
                p_mensaje := 'CARGA_EXCEDE_TANQUE: La cantidad (' || p_cantidad || ' '
                             || CASE v_grupo WHEN 'GAS' THEN 'm3' ELSE 'L' END
                             || ') supera la capacidad del tanque (' || v_tanque || ' '
                             || CASE v_grupo WHEN 'GAS' THEN 'm3' ELSE 'L' END
                             || '). La venta no se puede realizar.';
                RETURN;
            END IF;
            v_acept := p_cantidad;
        ELSE
            -- 3. Venta en bidon: reglas y tope --------------------------------
            IF v_grupo = 'GAS' THEN
                crear_alerta('BIDON_NO_PERMITIDO',
                             'Intento de venta de combustible GAS en bidon.',
                             v_fecha, NULL, NULL, p_ci_comprador);
                p_estado  := 'RECHAZADA';
                p_mensaje := 'El GAS no se vende en bidon.';
                RETURN;
            END IF;

            BEGIN
                SELECT id_regla_bidon, periodo_dias, estado_subvencion, fecha_inicio,
                       cantidad_tope, cantidad_subvencionada
                  INTO v_id_bidon, v_b_periodo, v_b_estado, v_b_inicio, v_b_tope, v_b_subv
                  FROM regla_bidon
                 WHERE fecha_inicio <= v_dia
                   AND (fecha_fin IS NULL OR fecha_fin >= v_dia)
                 ORDER BY fecha_inicio DESC
                 FETCH FIRST 1 ROW ONLY;
            EXCEPTION WHEN NO_DATA_FOUND THEN
                crear_alerta('BIDON_NO_PERMITIDO',
                             'No existe regla de bidon vigente: la venta en bidon esta prohibida.',
                             v_fecha, NULL, NULL, p_ci_comprador);
                p_estado  := 'RECHAZADA';
                p_mensaje := 'No hay regla de bidon vigente: venta en bidon prohibida.';
                RETURN;
            END;

            v_b_desde := inicio_bloque(v_b_inicio, v_b_periodo, v_dia);
            v_b_hasta := v_b_desde + v_b_periodo;
            v_b_rest  := v_b_tope - consumo_bidon(p_ci_comprador, v_b_desde, v_b_hasta, 0);

            IF v_b_rest <= 0 THEN
                crear_alerta('BIDON_TOPE_EXCEDIDO',
                             'Tope de bidon agotado en el periodo. Se pidio ' || p_cantidad || '.',
                             v_fecha, NULL, NULL, p_ci_comprador);
                p_estado  := 'RECHAZADA';
                p_mensaje := 'Tope de bidon agotado en el periodo.';
                RETURN;
            END IF;

            IF p_cantidad > v_b_rest THEN
                v_acept  := v_b_rest;
                v_rechaz := p_cantidad - v_b_rest;
                v_alerta_tope := TRUE;
            ELSE
                v_acept := p_cantidad;
            END IF;

            IF v_b_estado = 'ACTIVA' THEN
                v_limite_bidon := GREATEST(v_b_subv - consumo_bidon(p_ci_comprador, v_b_desde, v_b_hasta, 1), 0);
            ELSE
                v_sub_aplica := FALSE;   -- subvencion INACTIVA: todo INTERNACIONAL
            END IF;
        END IF;

        -- 4. Subvencion: precio subvencionado, cupo y huella --------------------
        IF v_sub_aplica THEN
            BEGIN
                SELECT id_regla_precio, precio_subvencionado
                  INTO v_id_regla_precio, v_precio_subv
                  FROM regla_precio
                 WHERE id_combustible = v_id_comb
                   AND fecha_inicio <= v_dia
                   AND (fecha_fin IS NULL OR fecha_fin >= v_dia)
                 ORDER BY fecha_inicio DESC
                 FETCH FIRST 1 ROW ONLY;
            EXCEPTION WHEN NO_DATA_FOUND THEN
                v_id_regla_precio := NULL;    -- combustible sin subsidio
            END;

            IF v_id_regla_precio IS NOT NULL THEN
                IF p_huella_ok = 0 THEN
                    v_alerta_huella := TRUE;
                END IF;

                -- Vehiculo de referencia: el de mayor tanque del grupo, que sea
                -- del comprador en VEHICULO y en RUAT a la vez.
                BEGIN
                    SELECT ve.id_tipo_vehiculo, r.id_tipo_servicio
                      INTO v_tv, v_ts
                      FROM ruat r
                      JOIN vehiculo ve   ON ve.placa_vehiculo = r.placa_vehiculo
                      JOIN combustible c ON c.id_combustible  = r.id_combustible
                     WHERE r.ci_propietario = p_ci_comprador
                       AND ve.ci            = p_ci_comprador
                       AND ve.estado        = 'ACTIVO'
                       AND c.grupo          = v_grupo
                     ORDER BY r.capacidad_tanque DESC, r.placa_vehiculo
                     FETCH FIRST 1 ROW ONLY;

                    SELECT id_regla_cupo, periodo_dias, cantidad_maxima, fecha_inicio
                      INTO v_id_regla_cupo, v_c_periodo, v_c_max, v_c_inicio
                      FROM regla_cupo
                     WHERE id_tipo_vehiculo = v_tv
                       AND id_tipo_servicio = v_ts
                       AND grupo            = v_grupo
                       AND fecha_inicio    <= v_dia
                       AND (fecha_fin IS NULL OR fecha_fin >= v_dia)
                     ORDER BY fecha_inicio DESC
                     FETCH FIRST 1 ROW ONLY;
                EXCEPTION WHEN NO_DATA_FOUND THEN
                    v_id_regla_cupo := NULL;   -- sin vehiculo o sin regla de cupo
                END;

                IF v_id_regla_cupo IS NOT NULL THEN
                    v_c_desde := inicio_bloque(v_c_inicio, v_c_periodo, v_dia);
                    v_c_hasta := v_c_desde + v_c_periodo;
                    v_c_rest  := GREATEST(v_c_max - consumo_subvencionado(p_ci_comprador, v_grupo, v_c_desde, v_c_hasta), 0);
                    IF p_huella_ok = 1 THEN
                        v_q_subv := LEAST(v_acept, v_c_rest);
                        IF v_es_bidon THEN
                            v_q_subv := LEAST(v_q_subv, v_limite_bidon);
                        END IF;
                    END IF;
                END IF;
            END IF;
        END IF;

        v_q_int := v_acept - v_q_subv;

        -- 5. Precio internacional (ultimo con fecha <= fecha de la venta) --------
        IF v_q_int > 0 THEN
            BEGIN
                SELECT id_precio_diario, precio_internacional_bs
                  INTO v_id_pd, v_precio_int
                  FROM precio_diario_referencia
                 WHERE id_combustible = v_id_comb
                   AND fecha <= v_dia
                 ORDER BY fecha DESC
                 FETCH FIRST 1 ROW ONLY;
            EXCEPTION WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20010, 'No existe precio internacional de referencia para esa fecha.');
            END;
        END IF;

        -- 6. Compras simultaneas (antes de insertar la venta actual) ------------
        SELECT COUNT(*) INTO v_n
          FROM venta
         WHERE ci_comprador   = p_ci_comprador
           AND id_dispensador <> p_id_dispensador
           AND fecha_hora BETWEEN v_fecha - NUMTODSINTERVAL(c_minutos_simultaneo, 'MINUTE')
                              AND v_fecha + NUMTODSINTERVAL(c_minutos_simultaneo, 'MINUTE');
        v_alerta_simul := (v_n > 0);

        -- 7. Insertar las ventas ---------------------------------------------------
        IF v_q_subv > 0 THEN
            INSERT INTO venta (id_dispensador, placa_vehiculo, id_regla_cupo, id_regla_precio,
                               fecha_hora, cantidad, tipo_precio, huella_verificada,
                               monto_total, precio_unitario, id_precio_diario,
                               ci_comprador, id_regla_bidon, id_usuario)
            VALUES (p_id_dispensador, p_placa, v_id_regla_cupo, v_id_regla_precio,
                    v_fecha, v_q_subv, 'SUBVENCIONADO', 1,
                    ROUND(v_q_subv * v_precio_subv, 2), v_precio_subv, NULL,
                    p_ci_comprador, v_id_bidon, p_id_usuario)
            RETURNING id_venta INTO p_id_venta_1;
        END IF;

        IF v_q_int > 0 THEN
            INSERT INTO venta (id_dispensador, placa_vehiculo, id_regla_cupo, id_regla_precio,
                               fecha_hora, cantidad, tipo_precio, huella_verificada,
                               monto_total, precio_unitario, id_precio_diario,
                               ci_comprador, id_regla_bidon, id_usuario)
            VALUES (p_id_dispensador, p_placa, v_id_regla_cupo, NULL,
                    v_fecha, v_q_int, 'INTERNACIONAL', p_huella_ok,
                    ROUND(v_q_int * v_precio_int, 2), v_precio_int, v_id_pd,
                    p_ci_comprador, v_id_bidon, p_id_usuario)
            RETURNING id_venta INTO v_id_int;
            IF p_id_venta_1 IS NULL THEN
                p_id_venta_1 := v_id_int;
            ELSE
                p_id_venta_2 := v_id_int;
            END IF;
        END IF;

        -- 8. Alertas ------------------------------------------------------------------
        IF v_alerta_huella THEN
            crear_alerta('SIN_HUELLA', 'Huella no verificada: venta a precio internacional.',
                         v_fecha, NULL, p_id_venta_1, NULL);
        END IF;
        IF v_alerta_comp THEN
            crear_alerta('COMPRADOR_NO_PROPIETARIO',
                         'El comprador ' || p_ci_comprador || ' no es el propietario registrado (' || v_dueno || ') del vehiculo.',
                         v_fecha, NULL, p_id_venta_1, NULL);
        END IF;
        IF v_alerta_prop THEN
            crear_alerta('PROPIETARIO_NO_COINCIDE',
                         'VEHICULO.CI (' || v_dueno || ') distinto del propietario en RUAT (' || v_ci_ruat || ').',
                         v_fecha, p_placa, NULL, NULL);
        END IF;
        IF v_alerta_tope THEN
            crear_alerta('BIDON_TOPE_EXCEDIDO',
                         'Se pidio ' || p_cantidad || ' en bidon; se rechazo el excedente de ' || v_rechaz || '.',
                         v_fecha, NULL, NULL, p_ci_comprador);
        END IF;
        IF v_alerta_simul THEN
            crear_alerta('COMPRAS_SIMULTANEAS',
                         'Compras de la misma persona en otro dispensador dentro de ' || c_minutos_simultaneo || ' minutos.',
                         v_fecha, NULL, NULL, p_ci_comprador);
        END IF;

        -- 9. Resultado ----------------------------------------------------------------
        v_texto := 'Subvencionado: ' || v_q_subv || '; internacional: ' || v_q_int;
        IF v_rechaz > 0 THEN
            p_estado  := 'PARCIAL';
            p_mensaje := v_texto || '; rechazado por tope de bidon: ' || v_rechaz;
        ELSE
            p_estado  := 'OK';
            p_mensaje := v_texto;
        END IF;
    END registrar_venta;

    ----------------------------------------------------------------------
    -- registrar_despacho
    ----------------------------------------------------------------------
    PROCEDURE registrar_despacho (
        p_id_usuario     IN  NUMBER,
        p_id_planta      IN  NUMBER,
        p_placa_cisterna IN  VARCHAR2,
        p_id_surtidor    IN  NUMBER,
        p_id_combustible IN  NUMBER,
        p_cantidad       IN  NUMBER,
        p_fecha_hora     IN  TIMESTAMP,
        p_estado         OUT VARCHAR2,
        p_mensaje        OUT VARCHAR2,
        p_id_despacho    OUT NUMBER
    ) IS
        v_fecha       TIMESTAMP;
        v_n           NUMBER;
        v_grupo       VARCHAR2(20);
        v_capacidad   NUMBER;
        v_med_cant    NUMBER;
        v_med_fecha   TIMESTAMP;
        v_despachado  NUMBER;
        v_vendido     NUMBER;
        v_estimada    NUMBER;
    BEGIN
        p_estado := NULL;  p_mensaje := NULL;  p_id_despacho := NULL;

        validar_usuario(p_id_usuario);
        IF p_cantidad IS NULL OR p_cantidad <= 0 THEN
            RAISE_APPLICATION_ERROR(-20021, 'La cantidad del despacho debe ser mayor que cero.');
        END IF;

        IF p_fecha_hora IS NULL THEN
            v_fecha := LOCALTIMESTAMP;
        ELSE
            v_fecha := p_fecha_hora;
        END IF;

        SELECT COUNT(*) INTO v_n FROM planta_almacenamiento WHERE id_planta = p_id_planta;
        IF v_n = 0 THEN
            RAISE_APPLICATION_ERROR(-20022, 'La planta no existe.');
        END IF;

        BEGIN
            SELECT grupo INTO v_grupo FROM combustible WHERE id_combustible = p_id_combustible;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20022, 'El combustible no existe.');
        END;

        BEGIN
            SELECT capacidad_maxima INTO v_capacidad FROM surtidor WHERE id_surtidor = p_id_surtidor;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20022, 'El surtidor no existe.');
        END;

        -- El surtidor debe tener un dispensador de ese combustible
        SELECT COUNT(*) INTO v_n
          FROM dispensador
         WHERE id_surtidor = p_id_surtidor AND id_combustible = p_id_combustible;
        IF v_n = 0 THEN
            RAISE_APPLICATION_ERROR(-20022, 'El surtidor no tiene dispensador de ese combustible.');
        END IF;

        -- Cisterna: obligatoria para LIQUIDO; el GAS puede llegar por ducto
        IF p_placa_cisterna IS NULL THEN
            IF v_grupo = 'LIQUIDO' THEN
                RAISE_APPLICATION_ERROR(-20023, 'Un combustible LIQUIDO exige placa de cisterna.');
            END IF;
        ELSE
            SELECT COUNT(*) INTO v_n FROM cisterna WHERE placa_cisterna = p_placa_cisterna;
            IF v_n = 0 THEN
                RAISE_APPLICATION_ERROR(-20024, 'La cisterna no existe.');
            END IF;
        END IF;

        -- Control de capacidad fisica (solo LIQUIDO con capacidad definida)
        IF v_grupo = 'LIQUIDO' AND v_capacidad IS NOT NULL THEN
            BEGIN
                SELECT cantidad_disponible, fecha_actualizacion
                  INTO v_med_cant, v_med_fecha
                  FROM existencia_surtidor
                 WHERE id_surtidor = p_id_surtidor
                   AND id_combustible = p_id_combustible
                   AND fecha_actualizacion <= v_fecha
                 ORDER BY fecha_actualizacion DESC
                 FETCH FIRST 1 ROW ONLY;
            EXCEPTION WHEN NO_DATA_FOUND THEN
                v_med_cant  := 0;
                v_med_fecha := TIMESTAMP '1900-01-01 00:00:00';
            END;

            SELECT NVL(SUM(cantidad), 0) INTO v_despachado
              FROM despacho
             WHERE id_surtidor = p_id_surtidor
               AND id_combustible = p_id_combustible
               AND estado = 'REGISTRADO'
               AND fecha_hora > v_med_fecha
               AND fecha_hora <= v_fecha;

            SELECT NVL(SUM(v.cantidad), 0) INTO v_vendido
              FROM venta v
              JOIN dispensador d ON d.id_dispensador = v.id_dispensador
             WHERE d.id_surtidor = p_id_surtidor
               AND d.id_combustible = p_id_combustible
               AND v.fecha_hora > v_med_fecha
               AND v.fecha_hora <= v_fecha;

            v_estimada := v_med_cant + v_despachado - v_vendido;

            IF v_estimada + p_cantidad > v_capacidad THEN
                INSERT INTO auditoria_general (ci, accion, id_registro_afectado, fecha_hora, ip_origen, modulo)
                VALUES ((SELECT ci FROM usuario_sistema WHERE id_usuario = p_id_usuario),
                        'RECHAZO_CAPACIDAD_SURTIDOR',
                        'SURTIDOR=' || p_id_surtidor || ';CANT=' || p_cantidad,
                        v_fecha,
                        SUBSTR(SYS_CONTEXT('USERENV', 'IP_ADDRESS'), 1, 45),
                        'DESPACHO');
                p_estado  := 'RECHAZADA';
                p_mensaje := 'Supera la capacidad del surtidor. Existencia estimada: ' || v_estimada
                             || ', cantidad: ' || p_cantidad || ', capacidad: ' || v_capacidad;
                RETURN;
            END IF;
        END IF;

        INSERT INTO despacho (id_planta, placa_cisterna, id_surtidor, id_combustible, cantidad, fecha_hora, estado, id_usuario)
        VALUES (p_id_planta, p_placa_cisterna, p_id_surtidor, p_id_combustible, p_cantidad, v_fecha, 'REGISTRADO', p_id_usuario)
        RETURNING id_despacho INTO p_id_despacho;

        p_estado  := 'OK';
        p_mensaje := 'Despacho registrado.';
    END registrar_despacho;

END PKG_OPERACIONES;
/

SHOW ERRORS PACKAGE PKG_OPERACIONES
SHOW ERRORS PACKAGE BODY PKG_OPERACIONES

-- ============================================================================
-- DISPARADORES DE AUDITORIA
-- Cada INSERT o UPDATE de VENTA o DESPACHO deja una fila en AUDITORIA_GENERAL
-- y su detalle en AUDITORIA_VENTA / AUDITORIA_DESPACHO. Como estas tablas
-- referencian a VENTA y DESPACHO por clave foranea, una venta o despacho
-- auditado ya no se puede borrar.
-- ============================================================================

CREATE OR REPLACE TRIGGER TRG_VENTA_AUDITORIA
AFTER INSERT OR UPDATE ON VENTA
FOR EACH ROW
DECLARE
    v_id_aud   NUMBER;
    v_nuevos   CLOB;
    v_ant      CLOB;
    v_accion   VARCHAR2(10);
BEGIN
    IF INSERTING THEN v_accion := 'INSERT'; ELSE v_accion := 'UPDATE'; END IF;
    v_nuevos := 'ID_VENTA=' || :NEW.ID_VENTA
             || ';DISPENSADOR=' || :NEW.ID_DISPENSADOR
             || ';PLACA=' || :NEW.PLACA_VEHICULO
             || ';BIDON=' || :NEW.ID_REGLA_BIDON
             || ';CI=' || :NEW.CI_COMPRADOR
             || ';CANTIDAD=' || :NEW.CANTIDAD
             || ';TIPO=' || :NEW.TIPO_PRECIO
             || ';PRECIO=' || :NEW.PRECIO_UNITARIO
             || ';MONTO=' || :NEW.MONTO_TOTAL
             || ';HUELLA=' || :NEW.HUELLA_VERIFICADA
             || ';USUARIO=' || :NEW.ID_USUARIO;
    IF UPDATING THEN
        v_ant := 'ID_VENTA=' || :OLD.ID_VENTA
              || ';DISPENSADOR=' || :OLD.ID_DISPENSADOR
              || ';PLACA=' || :OLD.PLACA_VEHICULO
              || ';BIDON=' || :OLD.ID_REGLA_BIDON
              || ';CI=' || :OLD.CI_COMPRADOR
              || ';CANTIDAD=' || :OLD.CANTIDAD
              || ';TIPO=' || :OLD.TIPO_PRECIO
              || ';PRECIO=' || :OLD.PRECIO_UNITARIO
              || ';MONTO=' || :OLD.MONTO_TOTAL
              || ';HUELLA=' || :OLD.HUELLA_VERIFICADA
              || ';USUARIO=' || :OLD.ID_USUARIO;
    END IF;

    INSERT INTO AUDITORIA_GENERAL (CI, ACCION, ID_REGISTRO_AFECTADO, IP_ORIGEN, MODULO)
    VALUES (:NEW.CI_COMPRADOR,
            v_accion,
            TO_CHAR(:NEW.ID_VENTA),
            SUBSTR(SYS_CONTEXT('USERENV', 'IP_ADDRESS'), 1, 45),
            'VENTA')
    RETURNING ID_AUDITORIA INTO v_id_aud;

    INSERT INTO AUDITORIA_VENTA (ID_VENTA, DATOS_NUEVOS, DATOS_ANTERIORES, ID_AUDITORIA)
    VALUES (:NEW.ID_VENTA, v_nuevos, v_ant, v_id_aud);
END;
/

CREATE OR REPLACE TRIGGER TRG_DESPACHO_AUDITORIA
AFTER INSERT OR UPDATE ON DESPACHO
FOR EACH ROW
DECLARE
    v_id_aud   NUMBER;
    v_nuevos   CLOB;
    v_ant      CLOB;
    v_accion   VARCHAR2(10);
    v_ci       VARCHAR2(25);
BEGIN
    IF INSERTING THEN v_accion := 'INSERT'; ELSE v_accion := 'UPDATE'; END IF;
    -- CI de quien registro el despacho (NULL si no se indico usuario)
    BEGIN
        SELECT CI INTO v_ci FROM USUARIO_SISTEMA WHERE ID_USUARIO = :NEW.ID_USUARIO;
    EXCEPTION WHEN NO_DATA_FOUND THEN
        v_ci := NULL;
    END;
    v_nuevos := 'ID_DESPACHO=' || :NEW.ID_DESPACHO
             || ';PLANTA=' || :NEW.ID_PLANTA
             || ';CISTERNA=' || :NEW.PLACA_CISTERNA
             || ';SURTIDOR=' || :NEW.ID_SURTIDOR
             || ';COMBUSTIBLE=' || :NEW.ID_COMBUSTIBLE
             || ';CANTIDAD=' || :NEW.CANTIDAD
             || ';ESTADO=' || :NEW.ESTADO
             || ';USUARIO=' || :NEW.ID_USUARIO;
    IF UPDATING THEN
        v_ant := 'ID_DESPACHO=' || :OLD.ID_DESPACHO
              || ';PLANTA=' || :OLD.ID_PLANTA
              || ';CISTERNA=' || :OLD.PLACA_CISTERNA
              || ';SURTIDOR=' || :OLD.ID_SURTIDOR
              || ';COMBUSTIBLE=' || :OLD.ID_COMBUSTIBLE
              || ';CANTIDAD=' || :OLD.CANTIDAD
              || ';ESTADO=' || :OLD.ESTADO
              || ';USUARIO=' || :OLD.ID_USUARIO;
    END IF;

    INSERT INTO AUDITORIA_GENERAL (CI, ACCION, ID_REGISTRO_AFECTADO, IP_ORIGEN, MODULO)
    VALUES (v_ci,
            v_accion,
            TO_CHAR(:NEW.ID_DESPACHO),
            SUBSTR(SYS_CONTEXT('USERENV', 'IP_ADDRESS'), 1, 45),
            'DESPACHO')
    RETURNING ID_AUDITORIA INTO v_id_aud;

    INSERT INTO AUDITORIA_DESPACHO (ID_DESPACHO, DATOS_NUEVOS, DATOS_ANTERIORES, ID_AUDITORIA)
    VALUES (:NEW.ID_DESPACHO, v_nuevos, v_ant, v_id_aud);
END;
/

SHOW ERRORS TRIGGER TRG_VENTA_AUDITORIA
SHOW ERRORS TRIGGER TRG_DESPACHO_AUDITORIA

-- Verificar que todo quedo VALID (debe devolver 4 filas con STATUS = VALID:
-- PACKAGE, PACKAGE BODY y los 2 TRIGGER)
SELECT OBJECT_NAME, OBJECT_TYPE, STATUS
  FROM USER_OBJECTS
 WHERE OBJECT_NAME IN ('PKG_OPERACIONES', 'TRG_VENTA_AUDITORIA', 'TRG_DESPACHO_AUDITORIA')
 ORDER BY OBJECT_NAME, OBJECT_TYPE;
