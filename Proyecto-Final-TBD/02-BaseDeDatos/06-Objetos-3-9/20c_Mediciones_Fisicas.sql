-- =====================================================================
-- 20c_Mediciones_Fisicas.sql   (Enunciado 3.9 - datos para diferencias)
-- Conexion: Proyecto_Combustibles (COMB). Ejecutar BLOQUE POR BLOQUE:
-- seleccione solo el bloque y pulse F5.
--
-- Hace dos cosas:
--  1) Borra las 4 mediciones de prueba del script 03 (2026-12-01 06:00),
--     que quedaron en medio del historial de la carga masiva.
--  2) Registra mediciones fisicas SIMULADAS el 2026-12-14 22:00 (justo
--     despues de la ultima operacion cargada):
--       - 3 estaciones con perdida de combustible (1,5 % a 4 %)
--       - 5 mediciones de control con error normal (menos de 0,1 %)
--     Estos datos son SIMULADOS y deben declararse asi en el informe.
-- =====================================================================
SET SERVEROUTPUT ON

-- ---------------------------------------------------------------------
-- BLOQUE 1. Borrar las 4 mediciones de prueba del script 03
-- ---------------------------------------------------------------------
SELECT id_existencia, id_surtidor, id_combustible, cantidad_disponible,
       TO_CHAR(fecha_actualizacion, 'YYYY-MM-DD HH24:MI') AS fecha
  FROM existencia_surtidor
 WHERE fecha_actualizacion = TIMESTAMP '2026-12-01 06:00:00'
 ORDER BY id_existencia;
-- Deben salir exactamente 4 filas (ids 1 a 4). Si salen otras, NO continue.

DELETE FROM existencia_surtidor
 WHERE fecha_actualizacion = TIMESTAMP '2026-12-01 06:00:00'
   AND id_existencia IN (1, 2, 3, 4);
COMMIT;

SELECT COUNT(*) AS mediciones_restantes,
       COUNT(DISTINCT id_surtidor || '-' || id_combustible) AS pares
  FROM existencia_surtidor;
-- Esperado: 108 y 108.

-- ---------------------------------------------------------------------
-- BLOQUE 2. Mediciones fisicas simuladas (2026-12-14 22:00)
-- real = existencia estimada * (1 + factor). Factor negativo = perdida.
-- Es idempotente: no repite una medicion ya registrada.
-- ---------------------------------------------------------------------
DECLARE
    TYPE t_esc IS RECORD (est NUMBER, comb NUMBER, factor NUMBER, nota VARCHAR2(30));
    TYPE t_tab IS TABLE OF t_esc;
    v_esc   t_tab := t_tab();
    v_fecha CONSTANT TIMESTAMP := TIMESTAMP '2026-12-14 22:00:00';
    v_surt  NUMBER;
    v_est   NUMBER;
    v_real  NUMBER;
    v_n     NUMBER;

    PROCEDURE add_esc(p_est NUMBER, p_comb NUMBER, p_factor NUMBER, p_nota VARCHAR2) IS
        r t_esc;
    BEGIN
        r.est := p_est; r.comb := p_comb; r.factor := p_factor; r.nota := p_nota;
        v_esc.EXTEND; v_esc(v_esc.COUNT) := r;
    END;
BEGIN
    add_esc(3, 1, -0.025,  'PERDIDA 2,5 %');
    add_esc(5, 4, -0.040,  'PERDIDA 4 %');
    add_esc(8, 1, -0.015,  'PERDIDA 1,5 %');
    add_esc(4, 4,  0.001,  'control');
    add_esc(6, 1, -0.001,  'control');
    add_esc(7, 4,  0.0008, 'control');
    add_esc(9, 1,  0,      'control');
    add_esc(10, 4, 0.0005, 'control');

    FOR i IN 1 .. v_esc.COUNT LOOP
        BEGIN
            SELECT MIN(s.id_surtidor) INTO v_surt
              FROM surtidor s JOIN dispensador d ON d.id_surtidor = s.id_surtidor
             WHERE s.id_estacion = v_esc(i).est AND d.id_combustible = v_esc(i).comb;
            IF v_surt IS NULL THEN
                DBMS_OUTPUT.PUT_LINE('Estacion ' || v_esc(i).est || ' combustible ' || v_esc(i).comb || ': sin surtidor, se omite.');
                CONTINUE;
            END IF;
            SELECT COUNT(*) INTO v_n FROM existencia_surtidor
             WHERE id_surtidor = v_surt AND id_combustible = v_esc(i).comb AND fecha_actualizacion = v_fecha;
            IF v_n > 0 THEN
                DBMS_OUTPUT.PUT_LINE('Estacion ' || v_esc(i).est || ': ya tenia medicion, se omite.');
                CONTINUE;
            END IF;
            v_est  := PKG_OPERACIONES.existencia_estimada(v_surt, v_esc(i).comb, v_fecha);
            v_real := ROUND(v_est * (1 + v_esc(i).factor), 2);
            INSERT INTO existencia_surtidor (id_surtidor, id_combustible, cantidad_disponible, fecha_actualizacion)
            VALUES (v_surt, v_esc(i).comb, v_real, v_fecha);
            DBMS_OUTPUT.PUT_LINE('Estacion ' || v_esc(i).est || ' surtidor ' || v_surt || ' comb ' || v_esc(i).comb
                || ': esperado ' || TO_CHAR(ROUND(v_est,2)) || '  real ' || TO_CHAR(v_real) || '  (' || v_esc(i).nota || ')');
        END;
    END LOOP;
    COMMIT;
END;
/

-- ---------------------------------------------------------------------
-- BLOQUE 3. Verificacion: el balance y las diferencias deben coincidir
-- ---------------------------------------------------------------------
SELECT id_estacion, id_surtidor, id_combustible, existencia_esperada, existencia_real, diferencia
  FROM v_diferencia_mediciones ORDER BY diferencia;

SELECT id_estacion, estacion, combustible, nro_mediciones, volumen_esperado, volumen_real,
       diferencia_neta, pct_diferencia
  FROM v_estaciones_diferencias ORDER BY diferencia_neta;
-- Esperado: exactamente 3 estaciones (3, 5 y 8). Las de control no aparecen.

SELECT COUNT(*) AS filas, MIN(existencia_estimada) AS min_existencia
  FROM v_balance_estacion;
