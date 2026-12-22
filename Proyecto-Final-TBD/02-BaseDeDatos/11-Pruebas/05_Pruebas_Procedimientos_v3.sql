-- ============================================================================
-- 05_Pruebas_Procedimientos.sql
-- Pruebas de PKG_OPERACIONES con resultados esperados calculados a mano.
--
-- Orden de ejecucion: 01 -> 03 -> 04 -> este script (F5 en SQL Developer).
-- Cada prueba imprime OK o FALLA con el valor esperado y el obtenido.
-- El script termina con ROLLBACK: no deja datos de prueba (los datos de
-- 03_Datos_Minimos.sql se conservan).
--
-- NOTA: este script NO se pudo ejecutar en Oracle al generarlo. Los valores
-- esperados son calculos manuales con los datos de 03_Datos_Minimos.sql:
--   precio subvencionado: gasolina normal 3.74 | diesel 3.72
--   precio internacional: normal 8.70 (desde 01-dic) y 9.048 (desde 08-dic),
--                         premium 12.18 | diesel 9.744 | GNV 2.784
--   cupo liquido (bloques de 7 dias desde 01-dic, el 09-dic cae en 08..14-dic):
--                         auto particular 40 | auto publico 100 | camion publico 200
--   bidon: tope 60, subvencionable 20, periodo 7 dias
--   fecha base de las pruebas F = 2026-12-09 10:00
-- Cada escenario usa personas nuevas (X01, X02...) para no mezclar consumos.
-- Usuarios de 03: las ventas las registra el cajero ID 2 y los despachos el
-- responsable de despacho ID 5 (los procedimientos reciben p_id_usuario).
-- ============================================================================

SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF

DECLARE
    F   CONSTANT TIMESTAMP := TIMESTAMP '2026-12-09 10:00:00';

    v_ok     NUMBER := 0;
    v_fail   NUMBER := 0;

    g_est    VARCHAR2(20);
    g_msg    VARCHAR2(400);
    g_v1     NUMBER;
    g_v2     NUMBER;
    g_d      NUMBER;

    n_antes  NUMBER;
    v_sx     NUMBER;   -- surtidor temporal de gasolina normal (30000 L) para las pruebas D
    v_dx     NUMBER;   -- su dispensador
    v_sg     NUMBER;   -- surtidor temporal de GNV

    g_cajero CONSTANT NUMBER := 2;    -- cajero1 (03_Datos_Minimos)
    g_resp   CONSTANT NUMBER := 5;    -- despacho1 (03_Datos_Minimos)

    ------------------------------------------------------------------
    -- Verificadores
    ------------------------------------------------------------------
    PROCEDURE chk_n (p_id VARCHAR2, p_desc VARCHAR2, p_esp NUMBER, p_obt NUMBER) IS
    BEGIN
        IF (p_esp IS NULL AND p_obt IS NULL)
           OR (p_esp IS NOT NULL AND p_obt IS NOT NULL AND ABS(p_esp - p_obt) < 0.00001) THEN
            v_ok := v_ok + 1;
            DBMS_OUTPUT.PUT_LINE('OK    ' || p_id || ' ' || p_desc);
        ELSE
            v_fail := v_fail + 1;
            DBMS_OUTPUT.PUT_LINE('FALLA ' || p_id || ' ' || p_desc
                || ' | esperado=' || NVL(TO_CHAR(p_esp), 'NULL')
                || ' obtenido='   || NVL(TO_CHAR(p_obt), 'NULL'));
        END IF;
    END chk_n;

    PROCEDURE chk_t (p_id VARCHAR2, p_desc VARCHAR2, p_esp VARCHAR2, p_obt VARCHAR2) IS
    BEGIN
        IF (p_esp IS NULL AND p_obt IS NULL) OR p_esp = p_obt THEN
            v_ok := v_ok + 1;
            DBMS_OUTPUT.PUT_LINE('OK    ' || p_id || ' ' || p_desc);
        ELSE
            v_fail := v_fail + 1;
            DBMS_OUTPUT.PUT_LINE('FALLA ' || p_id || ' ' || p_desc
                || ' | esperado=' || NVL(p_esp, 'NULL') || ' obtenido=' || NVL(p_obt, 'NULL'));
        END IF;
    END chk_t;

    -- Valor numerico / texto de una columna de VENTA
    FUNCTION gn (p_id NUMBER, p_col VARCHAR2) RETURN NUMBER IS
        v NUMBER;
    BEGIN
        IF p_id IS NULL THEN RETURN NULL; END IF;
        EXECUTE IMMEDIATE 'SELECT ' || p_col || ' FROM venta WHERE id_venta = :1' INTO v USING p_id;
        RETURN v;
    END gn;

    FUNCTION gt (p_id NUMBER, p_col VARCHAR2) RETURN VARCHAR2 IS
        v VARCHAR2(200);
    BEGIN
        IF p_id IS NULL THEN RETURN NULL; END IF;
        EXECUTE IMMEDIATE 'SELECT ' || p_col || ' FROM venta WHERE id_venta = :1' INTO v USING p_id;
        RETURN v;
    END gt;

    -- Comprueba tipo, cantidad y monto de una fila de VENTA
    PROCEDURE chk_v (p_id VARCHAR2, p_venta NUMBER, p_tipo VARCHAR2, p_cant NUMBER, p_monto NUMBER) IS
    BEGIN
        chk_t(p_id, 'tipo_precio',  p_tipo,  gt(p_venta, 'TIPO_PRECIO'));
        chk_n(p_id, 'cantidad',     p_cant,  gn(p_venta, 'CANTIDAD'));
        chk_n(p_id, 'monto_total',  p_monto, gn(p_venta, 'MONTO_TOTAL'));
    END chk_v;

    -- Cantidad de alertas de un tipo con cada ancla
    FUNCTION na_venta (p_tipo VARCHAR2, p_venta NUMBER) RETURN NUMBER IS
        n NUMBER;
    BEGIN
        SELECT COUNT(*) INTO n FROM alerta WHERE tipo_alerta = p_tipo AND id_venta = p_venta;
        RETURN n;
    END na_venta;

    FUNCTION na_ci (p_tipo VARCHAR2, p_ci VARCHAR2) RETURN NUMBER IS
        n NUMBER;
    BEGIN
        SELECT COUNT(*) INTO n FROM alerta WHERE tipo_alerta = p_tipo AND ci = p_ci;
        RETURN n;
    END na_ci;

    FUNCTION na_placa (p_tipo VARCHAR2, p_placa VARCHAR2) RETURN NUMBER IS
        n NUMBER;
    BEGIN
        SELECT COUNT(*) INTO n FROM alerta WHERE tipo_alerta = p_tipo AND placa_vehiculo = p_placa;
        RETURN n;
    END na_placa;

    FUNCTION n_aud (p_modulo VARCHAR2, p_accion VARCHAR2) RETURN NUMBER IS
        n NUMBER;
    BEGIN
        SELECT COUNT(*) INTO n FROM auditoria_general WHERE modulo = p_modulo AND accion = p_accion;
        RETURN n;
    END n_aud;

    ------------------------------------------------------------------
    -- Preparacion de datos de prueba
    ------------------------------------------------------------------
    PROCEDURE mk_persona (p_ci VARCHAR2) IS
    BEGIN
        INSERT INTO persona (ci, nombre, apellido) VALUES (p_ci, 'PRUEBA', p_ci);
    END mk_persona;

    -- Crea persona + vehiculo + RUAT (propietario en RUAT = p_ci_ruat o el mismo)
    PROCEDURE mk_duenio (p_ci VARCHAR2, p_placa VARCHAR2, p_tv NUMBER, p_ts NUMBER,
                         p_comb NUMBER, p_tanque NUMBER, p_ci_ruat VARCHAR2 DEFAULT NULL) IS
    BEGIN
        INSERT INTO persona (ci, nombre, apellido) VALUES (p_ci, 'PRUEBA', p_ci);
        INSERT INTO vehiculo (placa_vehiculo, ci, id_tipo_vehiculo) VALUES (p_placa, p_ci, p_tv);
        INSERT INTO ruat (placa_vehiculo, marca, modelo, capacidad_tanque, id_tipo_servicio,
                          ci_propietario, id_combustible)
        VALUES (p_placa, 'PRUEBA', 'PRUEBA', p_tanque, p_ts, NVL(p_ci_ruat, p_ci), p_comb);
    END mk_duenio;

    PROCEDURE vta (p_disp NUMBER, p_ci VARCHAR2, p_placa VARCHAR2, p_cant NUMBER,
                   p_huella NUMBER, p_ts TIMESTAMP) IS
    BEGIN
        pkg_operaciones.registrar_venta(g_cajero, p_disp, p_ci, p_placa, p_cant, p_huella, p_ts,
                                        g_est, g_msg, g_v1, g_v2);
    END vta;

    PROCEDURE desp (p_planta NUMBER, p_cist VARCHAR2, p_surt NUMBER, p_comb NUMBER,
                    p_cant NUMBER, p_ts TIMESTAMP) IS
    BEGIN
        pkg_operaciones.registrar_despacho(g_resp, p_planta, p_cist, p_surt, p_comb, p_cant, p_ts,
                                           g_est, g_msg, g_d);
    END desp;

BEGIN
    -- Comprobacion previa
    SELECT COUNT(*) INTO n_antes FROM regla_cupo;
    IF n_antes <> 4 THEN
        DBMS_OUTPUT.PUT_LINE('ATENCION: faltan datos de 03_Datos_Minimos.sql (REGLA_CUPO tiene ' || n_antes || ' filas, se esperaban 4).');
    END IF;

    ------------------------------------------------------------------
    -- V-01 Venta subvencionada simple (30 L dentro del cupo de 40)
    ------------------------------------------------------------------
    mk_duenio('X01', 'XT-01', 1, 1, 1, 50);
    n_antes := n_aud('VENTA', 'INSERT');
    vta(1, 'X01', 'XT-01', 30, 1, F);
    chk_t('V-01', 'estado', 'OK', g_est);
    chk_n('V-01', 'no hay segunda venta', NULL, g_v2);
    chk_v('V-01', g_v1, 'SUBVENCIONADO', 30, 112.20);
    chk_n('V-01', 'precio_unitario 3.74', 3.74, gn(g_v1, 'PRECIO_UNITARIO'));
    chk_n('V-01', 'id_regla_cupo = 1', 1, gn(g_v1, 'ID_REGLA_CUPO'));
    chk_n('V-01', 'id_regla_precio = 1', 1, gn(g_v1, 'ID_REGLA_PRECIO'));
    chk_n('V-01', 'huella_verificada = 1', 1, gn(g_v1, 'HUELLA_VERIFICADA'));
    chk_n('V-01', 'id_usuario = cajero 2', 2, gn(g_v1, 'ID_USUARIO'));
    chk_n('V-01', 'el trigger audito la venta (+1)', n_antes + 1, n_aud('VENTA', 'INSERT'));

    ------------------------------------------------------------------
    -- V-02 Cupo superado: 30 + 20 (restan 10) -> dos filas; luego 5 -> todo internacional
    ------------------------------------------------------------------
    mk_duenio('X02', 'XT-02', 1, 1, 1, 50);
    vta(1, 'X02', 'XT-02', 30, 1, F);
    vta(1, 'X02', 'XT-02', 20, 1, F + INTERVAL '1' HOUR);
    chk_t('V-02a', 'estado', 'OK', g_est);
    chk_v('V-02a', g_v1, 'SUBVENCIONADO', 10, 37.40);
    chk_v('V-02b', g_v2, 'INTERNACIONAL', 10, 90.48);
    chk_n('V-02b', 'precio internacional 9.048', 9.048, gn(g_v2, 'PRECIO_UNITARIO'));
    chk_n('V-02b', 'usa el precio diario del 08-dic (id 6)', 6, gn(g_v2, 'ID_PRECIO_DIARIO'));
    chk_n('V-02b', 'internacional lleva id_regla_cupo = 1', 1, gn(g_v2, 'ID_REGLA_CUPO'));
    chk_n('V-02b', 'internacional sin regla de precio', NULL, gn(g_v2, 'ID_REGLA_PRECIO'));
    vta(1, 'X02', 'XT-02', 5, 1, F + INTERVAL '2' HOUR);
    chk_v('V-02c', g_v1, 'INTERNACIONAL', 5, 45.24);
    chk_n('V-02c', 'sin segunda venta', NULL, g_v2);
    -- Bloque siguiente (15..21 dic): el cupo se reinicia
    vta(1, 'X02', 'XT-02', 40, 1, TIMESTAMP '2026-12-15 10:00:00');
    chk_v('V-02d', g_v1, 'SUBVENCIONADO', 40, 149.60);
    chk_n('V-02d', 'sin segunda venta (cupo nuevo)', NULL, g_v2);

    ------------------------------------------------------------------
    -- V-03 Sin huella: todo internacional + alerta SIN_HUELLA
    ------------------------------------------------------------------
    mk_duenio('X03', 'XT-03', 1, 1, 1, 50);
    vta(1, 'X03', 'XT-03', 20, 0, F);
    chk_v('V-03', g_v1, 'INTERNACIONAL', 20, 180.96);
    chk_n('V-03', 'huella_verificada = 0', 0, gn(g_v1, 'HUELLA_VERIFICADA'));
    chk_n('V-03', 'lleva id_regla_cupo = 1', 1, gn(g_v1, 'ID_REGLA_CUPO'));
    chk_n('V-03', 'alerta SIN_HUELLA = 1', 1, na_venta('SIN_HUELLA', g_v1));

    ------------------------------------------------------------------
    -- V-04 Comprador distinto del propietario
    ------------------------------------------------------------------
    mk_duenio('X04', 'XT-04', 1, 1, 1, 50);
    mk_persona('X05');
    mk_duenio('X06', 'XT-06', 1, 1, 1, 50);
    vta(1, 'X05', 'XT-04', 20, 1, F);        -- X05 no tiene vehiculo propio
    chk_v('V-04a', g_v1, 'INTERNACIONAL', 20, 180.96);
    chk_n('V-04a', 'sin cupo (id_regla_cupo NULL)', NULL, gn(g_v1, 'ID_REGLA_CUPO'));
    chk_n('V-04a', 'alerta COMPRADOR_NO_PROPIETARIO = 1', 1, na_venta('COMPRADOR_NO_PROPIETARIO', g_v1));
    vta(1, 'X06', 'XT-04', 10, 1, F);        -- X06 gasta su propio cupo
    chk_v('V-04b', g_v1, 'SUBVENCIONADO', 10, 37.40);
    chk_n('V-04b', 'usa cupo 1 del comprador', 1, gn(g_v1, 'ID_REGLA_CUPO'));
    chk_n('V-04b', 'alerta COMPRADOR_NO_PROPIETARIO = 1', 1, na_venta('COMPRADOR_NO_PROPIETARIO', g_v1));

    ------------------------------------------------------------------
    -- V-05 VEHICULO.CI distinto de RUAT.CI_PROPIETARIO
    ------------------------------------------------------------------
    mk_persona('X08');
    mk_duenio('X07', 'XT-05', 1, 1, 1, 40, 'X08');
    vta(1, 'X07', 'XT-05', 10, 1, F);
    chk_v('V-05', g_v1, 'INTERNACIONAL', 10, 90.48);
    chk_n('V-05', 'sin cupo (el vehiculo no cuenta)', NULL, gn(g_v1, 'ID_REGLA_CUPO'));
    chk_n('V-05', 'alerta PROPIETARIO_NO_COINCIDE en la placa = 1', 1, na_placa('PROPIETARIO_NO_COINCIDE', 'XT-05'));

    ------------------------------------------------------------------
    -- V-06 Gasolina premium (sin subsidio): siempre internacional, sin cupo
    ------------------------------------------------------------------
    mk_duenio('X09', 'XT-09', 1, 1, 1, 50);
    vta(4, 'X09', 'XT-09', 10, 1, F);
    chk_v('V-06', g_v1, 'INTERNACIONAL', 10, 121.80);
    chk_n('V-06', 'precio diario de premium (id 3)', 3, gn(g_v1, 'ID_PRECIO_DIARIO'));
    chk_n('V-06', 'sin id_regla_cupo', NULL, gn(g_v1, 'ID_REGLA_CUPO'));
    chk_n('V-06', 'sin id_regla_precio', NULL, gn(g_v1, 'ID_REGLA_PRECIO'));

    ------------------------------------------------------------------
    -- V-07 Compras simultaneas en dispensadores distintos
    ------------------------------------------------------------------
    mk_duenio('X10', 'XT-10', 1, 1, 1, 50);
    vta(1, 'X10', 'XT-10', 5, 1, F);
    chk_n('V-07a', 'primera compra: sin alerta', 0, na_ci('COMPRAS_SIMULTANEAS', 'X10'));
    vta(3, 'X10', 'XT-10', 5, 1, F + INTERVAL '3' MINUTE);
    chk_n('V-07b', 'segunda a 3 min en otro dispensador: alerta = 1', 1, na_ci('COMPRAS_SIMULTANEAS', 'X10'));
    vta(3, 'X10', 'XT-10', 5, 1, F + INTERVAL '20' MINUTE);
    chk_n('V-07c', 'tercera a 20 min: no suma alerta (sigue 1)', 1, na_ci('COMPRAS_SIMULTANEAS', 'X10'));

    ------------------------------------------------------------------
    -- V-08 Carga mayor que el tanque (60 L en tanque de 50 L): desde 29_PKG_OPERACIONES_v3 (regla de tanque)
    --      la venta se RECHAZA y queda alerta CARGA_EXCEDE_TANQUE anclada a la placa
    ------------------------------------------------------------------
    mk_duenio('X11', 'XT-11', 1, 1, 1, 50);
    vta(1, 'X11', 'XT-11', 60, 1, F);
    chk_t('V-08', 'estado RECHAZADA (carga mayor que el tanque)', 'RECHAZADA', g_est);
    chk_n('V-08', 'no se creo venta', NULL, g_v1);
    chk_n('V-08', 'alerta CARGA_EXCEDE_TANQUE anclada a la placa = 1', 1, na_placa('CARGA_EXCEDE_TANQUE', 'XT-11'));

    ------------------------------------------------------------------
    -- V-09 Diesel de camion de transporte publico (cupo 200)
    ------------------------------------------------------------------
    mk_duenio('X12', 'XT-12', 3, 2, 4, 300);
    vta(2, 'X12', 'XT-12', 150, 1, F);
    chk_v('V-09a', g_v1, 'SUBVENCIONADO', 150, 558.00);
    chk_n('V-09a', 'regla de cupo 4 (camion publico)', 4, gn(g_v1, 'ID_REGLA_CUPO'));
    chk_n('V-09a', 'regla de precio 2 (diesel)', 2, gn(g_v1, 'ID_REGLA_PRECIO'));
    vta(2, 'X12', 'XT-12', 100, 1, F + INTERVAL '1' HOUR);
    chk_v('V-09b', g_v1, 'SUBVENCIONADO', 50, 186.00);
    chk_v('V-09c', g_v2, 'INTERNACIONAL', 50, 487.20);
    chk_n('V-09c', 'precio diario diesel (id 4)', 4, gn(g_v2, 'ID_PRECIO_DIARIO'));

    ------------------------------------------------------------------
    -- V-10 GNV: sin regla de precio -> internacional y sin cupo
    ------------------------------------------------------------------
    mk_duenio('X13', 'XT-13', 1, 2, 5, 60);
    vta(6, 'X13', 'XT-13', 40, 1, F);
    chk_v('V-10', g_v1, 'INTERNACIONAL', 40, 111.36);
    chk_n('V-10', 'precio diario GNV (id 5)', 5, gn(g_v1, 'ID_PRECIO_DIARIO'));
    chk_n('V-10', 'sin id_regla_cupo', NULL, gn(g_v1, 'ID_REGLA_CUPO'));

    ------------------------------------------------------------------
    -- B-01 Bidon con cupo: 15, luego 30, luego 30 (tope 60), luego 10
    ------------------------------------------------------------------
    mk_duenio('X14', 'XT-14', 1, 1, 1, 50);
    vta(1, 'X14', NULL, 15, 1, F);
    chk_t('B-01a', 'estado', 'OK', g_est);
    chk_v('B-01a', g_v1, 'SUBVENCIONADO', 15, 56.10);
    chk_t('B-01a', 'bidon: placa NULL', NULL, gt(g_v1, 'PLACA_VEHICULO'));
    chk_n('B-01a', 'id_regla_bidon = 1', 1, gn(g_v1, 'ID_REGLA_BIDON'));
    chk_n('B-01a', 'lleva id_regla_cupo = 1', 1, gn(g_v1, 'ID_REGLA_CUPO'));

    vta(1, 'X14', NULL, 30, 1, F + INTERVAL '1' HOUR);
    chk_t('B-01b', 'estado', 'OK', g_est);
    chk_v('B-01b', g_v1, 'SUBVENCIONADO', 5, 18.70);        -- restan 5 de los 20 subvencionables
    chk_v('B-01b2', g_v2, 'INTERNACIONAL', 25, 226.20);

    vta(1, 'X14', NULL, 30, 1, F + INTERVAL '2' HOUR);       -- tope usado 45, restan 15
    chk_t('B-01c', 'estado PARCIAL', 'PARCIAL', g_est);
    chk_v('B-01c', g_v1, 'INTERNACIONAL', 15, 135.72);
    chk_n('B-01c', 'sin segunda venta', NULL, g_v2);
    chk_n('B-01c', 'alerta BIDON_TOPE_EXCEDIDO = 1', 1, na_ci('BIDON_TOPE_EXCEDIDO', 'X14'));

    vta(1, 'X14', NULL, 10, 1, F + INTERVAL '3' HOUR);       -- tope agotado
    chk_t('B-01d', 'estado RECHAZADA', 'RECHAZADA', g_est);
    chk_n('B-01d', 'no se creo venta', NULL, g_v1);
    chk_n('B-01d', 'alerta BIDON_TOPE_EXCEDIDO = 2', 2, na_ci('BIDON_TOPE_EXCEDIDO', 'X14'));
    SELECT SUM(cantidad) INTO n_antes FROM venta WHERE ci_comprador = 'X14';
    chk_n('B-01', 'total vendido en bidon = tope 60', 60, n_antes);

    ------------------------------------------------------------------
    -- B-02 Bidon de una persona sin vehiculo: todo internacional
    ------------------------------------------------------------------
    mk_persona('X15');
    vta(1, 'X15', NULL, 10, 1, F);
    chk_v('B-02', g_v1, 'INTERNACIONAL', 10, 90.48);
    chk_n('B-02', 'sin id_regla_cupo', NULL, gn(g_v1, 'ID_REGLA_CUPO'));
    chk_n('B-02', 'id_regla_bidon = 1', 1, gn(g_v1, 'ID_REGLA_BIDON'));

    ------------------------------------------------------------------
    -- B-03 GNV en bidon: rechazado
    ------------------------------------------------------------------
    mk_persona('X16');
    vta(6, 'X16', NULL, 10, 1, F);
    chk_t('B-03', 'estado RECHAZADA', 'RECHAZADA', g_est);
    chk_n('B-03', 'no se creo venta', NULL, g_v1);
    chk_n('B-03', 'alerta BIDON_NO_PERMITIDO = 1', 1, na_ci('BIDON_NO_PERMITIDO', 'X16'));

    ------------------------------------------------------------------
    -- B-04 Premium en bidon: permitido, siempre internacional
    ------------------------------------------------------------------
    mk_persona('X17');
    vta(4, 'X17', NULL, 10, 1, F);
    chk_v('B-04', g_v1, 'INTERNACIONAL', 10, 121.80);

    ------------------------------------------------------------------
    -- B-05 Sin regla de bidon vigente (antes del 01-dic): prohibido
    ------------------------------------------------------------------
    mk_persona('X18');
    vta(1, 'X18', NULL, 10, 1, TIMESTAMP '2026-11-15 10:00:00');
    chk_t('B-05', 'estado RECHAZADA', 'RECHAZADA', g_est);
    chk_n('B-05', 'alerta BIDON_NO_PERMITIDO = 1', 1, na_ci('BIDON_NO_PERMITIDO', 'X18'));

    ------------------------------------------------------------------
    -- B-06 Subvencion de bidon INACTIVA: todo internacional
    ------------------------------------------------------------------
    mk_duenio('X19', 'XT-19', 1, 1, 1, 50);
    UPDATE regla_bidon SET estado_subvencion = 'INACTIVA' WHERE id_regla_bidon = 1;
    vta(1, 'X19', NULL, 10, 1, F);
    chk_v('B-06', g_v1, 'INTERNACIONAL', 10, 90.48);
    chk_n('B-06', 'sin id_regla_cupo', NULL, gn(g_v1, 'ID_REGLA_CUPO'));
    UPDATE regla_bidon SET estado_subvencion = 'ACTIVA' WHERE id_regla_bidon = 1;

    ------------------------------------------------------------------
    -- E-xx Datos de entrada invalidos (errores ORA-20xxx)
    ------------------------------------------------------------------
    BEGIN
        vta(1, 'X01', 'XT-01', 0, 1, F);
        chk_n('E-01', 'cantidad 0 debe fallar', -20001, 0);
    EXCEPTION WHEN OTHERS THEN
        chk_n('E-01', 'cantidad 0', -20001, SQLCODE);
    END;
    BEGIN
        vta(999, 'X01', 'XT-01', 5, 1, F);
        chk_n('E-02', 'dispensador inexistente debe fallar', -20002, 0);
    EXCEPTION WHEN OTHERS THEN
        chk_n('E-02', 'dispensador inexistente', -20002, SQLCODE);
    END;
    BEGIN
        vta(1, 'NOEXISTE', 'XT-01', 5, 1, F);
        chk_n('E-03', 'persona inexistente debe fallar', -20004, 0);
    EXCEPTION WHEN OTHERS THEN
        chk_n('E-03', 'persona inexistente', -20004, SQLCODE);
    END;
    BEGIN
        vta(1, 'X01', 'NOEXISTE', 5, 1, F);
        chk_n('E-04', 'vehiculo inexistente debe fallar', -20005, 0);
    EXCEPTION WHEN OTHERS THEN
        chk_n('E-04', 'vehiculo inexistente', -20005, SQLCODE);
    END;
    BEGIN
        vta(1, 'X01', 'XT-01', 5, 1, TIMESTAMP '2026-11-15 10:00:00');
        chk_n('E-05', 'sin precio internacional debe fallar', -20010, 0);
    EXCEPTION WHEN OTHERS THEN
        chk_n('E-05', 'sin precio internacional el 15-nov', -20010, SQLCODE);
    END;
    BEGIN
        vta(1, 'X01', 'XT-01', 5, 2, F);
        chk_n('E-06', 'huella = 2 debe fallar', -20001, 0);
    EXCEPTION WHEN OTHERS THEN
        chk_n('E-06', 'huella = 2', -20001, SQLCODE);
    END;


    -- E-07..E-09 usuario que opera
    BEGIN
        pkg_operaciones.registrar_venta(NULL, 1, 'X01', 'XT-01', 5, 1, F, g_est, g_msg, g_v1, g_v2);
        chk_n('E-07', 'usuario NULL debe fallar', -20006, 0);
    EXCEPTION WHEN OTHERS THEN
        chk_n('E-07', 'usuario NULL', -20006, SQLCODE);
    END;
    BEGIN
        pkg_operaciones.registrar_venta(99999, 1, 'X01', 'XT-01', 5, 1, F, g_est, g_msg, g_v1, g_v2);
        chk_n('E-08', 'usuario inexistente debe fallar', -20007, 0);
    EXCEPTION WHEN OTHERS THEN
        chk_n('E-08', 'usuario inexistente', -20007, SQLCODE);
    END;
    UPDATE usuario_sistema SET estado = 'BLOQUEADO' WHERE id_usuario = 3;
    BEGIN
        pkg_operaciones.registrar_despacho(3, 1, 'CIS-001', 4, 1, 100, F, g_est, g_msg, g_d);
        chk_n('E-09', 'usuario bloqueado debe fallar', -20007, 0);
    EXCEPTION WHEN OTHERS THEN
        chk_n('E-09', 'usuario bloqueado', -20007, SQLCODE);
    END;

    ------------------------------------------------------------------
    -- D-xx Despachos y control de capacidad del surtidor 4 (30000 L, normal)
    --   Medicion: 10000 L el 01-dic 06:00
    ------------------------------------------------------------------
    -- v3: se usan surtidores TEMPORALES (el surtidor 4 real ya tiene existencia simulada de la carga masiva,
    -- y su estimada puede superar la capacidad). Se deshacen con el ROLLBACK final.
    INSERT INTO surtidor (id_estacion, capacidad_maxima) VALUES (1, 30000) RETURNING id_surtidor INTO v_sx;
    INSERT INTO existencia_surtidor (id_surtidor, id_combustible, cantidad_disponible, fecha_actualizacion)
    VALUES (v_sx, 1, 10000, TIMESTAMP '2026-12-01 06:00:00');
    INSERT INTO dispensador (id_surtidor, id_combustible, numero_manguera) VALUES (v_sx, 1, 'M1') RETURNING id_dispensador INTO v_dx;
    INSERT INTO surtidor (id_estacion, capacidad_maxima) VALUES (1, 100000) RETURNING id_surtidor INTO v_sg;
    INSERT INTO existencia_surtidor (id_surtidor, id_combustible, cantidad_disponible, fecha_actualizacion)
    VALUES (v_sg, 5, 0, TIMESTAMP '2026-12-01 06:00:00');
    INSERT INTO dispensador (id_surtidor, id_combustible, numero_manguera) VALUES (v_sg, 5, 'M1');

    n_antes := n_aud('DESPACHO', 'INSERT');
    desp(1, 'CIS-001', v_sx, 1, 15000, TIMESTAMP '2026-12-09 08:00:00');      -- 10000+15000 = 25000
    chk_t('D-01', 'estado OK', 'OK', g_est);
    chk_n('D-01', 'el trigger audito el despacho (+1)', n_antes + 1, n_aud('DESPACHO', 'INSERT'));
    SELECT COUNT(*) INTO n_antes FROM despacho WHERE id_despacho = g_d AND id_usuario = 5;
    chk_n('D-01', 'id_usuario = responsable 5', 1, n_antes);
    SELECT COUNT(*) INTO n_antes FROM auditoria_general
     WHERE modulo = 'DESPACHO' AND accion = 'INSERT' AND id_registro_afectado = TO_CHAR(g_d) AND ci = '1000012';
    chk_n('D-01', 'la auditoria guarda el CI de quien despacho', 1, n_antes);

    n_antes := n_aud('DESPACHO', 'RECHAZO_CAPACIDAD_SURTIDOR');
    desp(1, 'CIS-001', v_sx, 1, 6000, TIMESTAMP '2026-12-09 09:00:00');       -- 25000+6000 = 31000 > 30000
    chk_t('D-02', 'estado RECHAZADA', 'RECHAZADA', g_est);
    chk_n('D-02', 'no se creo despacho', NULL, g_d);
    chk_n('D-02', 'auditoria RECHAZO_CAPACIDAD_SURTIDOR (+1)', n_antes + 1, n_aud('DESPACHO', 'RECHAZO_CAPACIDAD_SURTIDOR'));

    -- Una venta de 40 L en el surtidor 4 reduce la existencia estimada
    mk_duenio('X20', 'XT-20', 1, 1, 1, 50);
    vta(v_dx, 'X20', 'XT-20', 40, 1, TIMESTAMP '2026-12-09 10:00:00');
    desp(1, 'CIS-001', v_sx, 1, 5000, TIMESTAMP '2026-12-09 11:00:00');       -- 25000-40 = 24960 + 5000 = 29960
    chk_t('D-03', 'estado OK (venta previa libera espacio)', 'OK', g_est);
    desp(1, 'CIS-001', v_sx, 1, 41, TIMESTAMP '2026-12-09 11:30:00');         -- 29960+41 = 30001 > 30000
    chk_t('D-04', 'estado RECHAZADA por 1 litro', 'RECHAZADA', g_est);
    desp(1, 'CIS-001', v_sx, 1, 40, TIMESTAMP '2026-12-09 11:45:00');         -- 29960+40 = 30000 (limite exacto)
    chk_t('D-05', 'estado OK en el limite exacto', 'OK', g_est);

    BEGIN
        desp(1, NULL, v_sx, 1, 100, TIMESTAMP '2026-12-09 12:00:00');
        chk_n('D-06', 'liquido sin cisterna debe fallar', -20023, 0);
    EXCEPTION WHEN OTHERS THEN
        chk_n('D-06', 'liquido sin cisterna', -20023, SQLCODE);
    END;

    desp(1, NULL, v_sg, 5, 5000, TIMESTAMP '2026-12-09 12:00:00');            -- GNV por gasoducto
    chk_t('D-07', 'GNV por gasoducto: estado OK', 'OK', g_est);
    SELECT COUNT(*) INTO n_antes FROM despacho WHERE id_despacho = g_d AND placa_cisterna IS NULL;
    chk_n('D-07', 'despacho sin placa de cisterna', 1, n_antes);

    BEGIN
        desp(1, 'CIS-001', v_sx, 1, 0, TIMESTAMP '2026-12-09 12:00:00');
        chk_n('D-08', 'cantidad 0 debe fallar', -20021, 0);
    EXCEPTION WHEN OTHERS THEN
        chk_n('D-08', 'cantidad 0', -20021, SQLCODE);
    END;
    BEGIN
        desp(1, 'CIS-001', v_sx, 4, 100, TIMESTAMP '2026-12-09 12:00:00');    -- el surtidor temporal no tiene dispensador diesel
        chk_n('D-09', 'surtidor sin ese combustible debe fallar', -20022, 0);
    EXCEPTION WHEN OTHERS THEN
        chk_n('D-09', 'surtidor sin ese combustible', -20022, SQLCODE);
    END;
    BEGIN
        desp(1, 'NOEXISTE', 4, 1, 100, TIMESTAMP '2026-12-09 12:00:00');
        chk_n('D-10', 'cisterna inexistente debe fallar', -20024, 0);
    EXCEPTION WHEN OTHERS THEN
        chk_n('D-10', 'cisterna inexistente', -20024, SQLCODE);
    END;

    DBMS_OUTPUT.PUT_LINE('------------------------------------------------------------');
    DBMS_OUTPUT.PUT_LINE('RESULTADO: ' || v_ok || ' OK, ' || v_fail || ' FALLAS');
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('ROLLBACK ejecutado: no quedan datos de prueba.');
EXCEPTION WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('ERROR NO ESPERADO: ' || SQLERRM);
    DBMS_OUTPUT.PUT_LINE(DBMS_UTILITY.FORMAT_ERROR_BACKTRACE);
    ROLLBACK;
END;
/
