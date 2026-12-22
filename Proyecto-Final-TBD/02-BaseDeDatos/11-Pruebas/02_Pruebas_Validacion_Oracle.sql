-- ============================================================
-- PRUEBAS DE VALIDACION EN ORACLE (modelo final, 29 tablas)
-- Archivo: 02_Pruebas_Validacion_Oracle.sql
--
-- ANTES DE EJECUTAR:
--  1. Ejecutar primero 01_Creacion_Tablas.sql en un esquema vacio.
--  2. Usar SQL Developer / SQL*Plus con AUTOCOMMIT DESACTIVADO.
--  3. PARTE A: consultas al diccionario de datos (no modifican nada).
--  4. PARTE B: datos de prueba + pruebas de integridad. Ejecutar el SETUP
--     completo y luego cada prueba por separado, tomando captura del
--     resultado. Al final ejecutar ROLLBACK.
--  5. En los mensajes de error, ESQUEMA es el nombre de tu usuario.
--  6. Este archivo solo contiene resultados ESPERADOS en comentarios.
-- ============================================================

-- ############################################################
-- PARTE A. CONSULTAS DE ESTRUCTURA
-- ############################################################

-- A-01 [Existencia de tablas] Listar las tablas del esquema y contarlas.
-- Esperado: La primera consulta lista las tablas; la segunda devuelve 29 (si el esquema contiene solo las tablas del proyecto).
SELECT table_name
FROM   user_tables
ORDER  BY table_name;

SELECT COUNT(*) AS total_tablas
FROM   user_tables;

-- A-02 [Existencia de tablas] Detectar tablas del modelo que falten.
-- Esperado: 0 filas seleccionadas.
SELECT COLUMN_VALUE AS tabla_esperada
FROM   TABLE(SYS.ODCIVARCHAR2LIST(
       'PERSONA',
       'EMPRESA_TRANSPORTE',
       'PLANTA_ALMACENAMIENTO',
       'COMBUSTIBLE',
       'TIPO_VEHICULO',
       'TIPO_SERVICIO',
       'REGLA',
       'ESTACION_SERVICIO',
       'USUARIO_SISTEMA',
       'CONDUCTOR',
       'CISTERNA',
       'EXISTENCIA_PLANTA',
       'PRECIO_COMBUSTIBLE',
       'VEHICULO',
       'RUAT',
       'REGLA_PRECIO',
       'REGLA_CUPO',
       'REGLA_BIDON',
       'SURTIDOR',
       'PRECIO_DIARIO_REFERENCIA',
       'EXISTENCIA_SURTIDOR',
       'DISPENSADOR',
       'DESPACHO',
       'VENTA',
       'ALERTA',
       'AUDITORIA_GENERAL',
       'AUDITORIA_REGLA',
       'AUDITORIA_VENTA',
       'AUDITORIA_DESPACHO'))
MINUS
SELECT table_name
FROM   user_tables;

-- A-03 [Existencia de tablas] Detectar tablas adicionales no previstas.
-- Esperado: 0 filas seleccionadas.
SELECT table_name
FROM   user_tables
MINUS
SELECT COLUMN_VALUE
FROM   TABLE(SYS.ODCIVARCHAR2LIST(
       'PERSONA',
       'EMPRESA_TRANSPORTE',
       'PLANTA_ALMACENAMIENTO',
       'COMBUSTIBLE',
       'TIPO_VEHICULO',
       'TIPO_SERVICIO',
       'REGLA',
       'ESTACION_SERVICIO',
       'USUARIO_SISTEMA',
       'CONDUCTOR',
       'CISTERNA',
       'EXISTENCIA_PLANTA',
       'PRECIO_COMBUSTIBLE',
       'VEHICULO',
       'RUAT',
       'REGLA_PRECIO',
       'REGLA_CUPO',
       'REGLA_BIDON',
       'SURTIDOR',
       'PRECIO_DIARIO_REFERENCIA',
       'EXISTENCIA_SURTIDOR',
       'DISPENSADOR',
       'DESPACHO',
       'VENTA',
       'ALERTA',
       'AUDITORIA_GENERAL',
       'AUDITORIA_REGLA',
       'AUDITORIA_VENTA',
       'AUDITORIA_DESPACHO'));

-- A-04 [Claves primarias] Listar las claves primarias y sus columnas.
-- Esperado: 29 filas: una por tabla, todas con una sola columna (position = 1). Los nombres son PK_<TABLA>.
SELECT c.table_name, c.constraint_name, cc.column_name, cc.position
FROM   user_constraints c
JOIN   user_cons_columns cc ON cc.constraint_name = c.constraint_name
WHERE  c.constraint_type = 'P'
ORDER  BY c.table_name, cc.position;

-- A-05 [Claves primarias] Comprobar que ninguna tabla quede sin clave primaria.
-- Esperado: 0 filas seleccionadas.
SELECT table_name FROM user_tables
MINUS
SELECT table_name FROM user_constraints WHERE constraint_type = 'P';

-- A-06 [Claves foraneas] Listar todas las claves foraneas con la tabla y columna que referencian.
-- Esperado: 50 filas. REGLA_ELIMINACION muestra NO ACTION en todas (no se definio ON DELETE). Debe coincidir con la tabla de relaciones del informe.
SELECT a.table_name        AS tabla_hija,
       a.column_name       AS columna_fk,
       c.constraint_name   AS restriccion,
       p.table_name        AS tabla_padre,
       b.column_name       AS columna_referenciada,
       c.delete_rule       AS regla_eliminacion
FROM   user_constraints c
JOIN   user_cons_columns a ON a.constraint_name = c.constraint_name
JOIN   user_constraints  p ON p.constraint_name = c.r_constraint_name
JOIN   user_cons_columns b ON b.constraint_name = p.constraint_name
                          AND b.position = a.position
WHERE  c.constraint_type = 'R'
ORDER  BY a.table_name, c.constraint_name;

-- A-07 [Claves foraneas] Contar claves foraneas por tabla hija.
-- Esperado: La suma de CANTIDAD_FK es 50. VENTA debe mostrar 8, DESPACHO 5, RUAT 4 y USUARIO_SISTEMA 3.
SELECT table_name, COUNT(*) AS cantidad_fk
FROM   user_constraints
WHERE  constraint_type = 'R'
GROUP  BY table_name
ORDER  BY table_name;

-- A-08 [Restricciones UNIQUE] Listar las restricciones UNIQUE y sus columnas.
-- Esperado: 25 filas que corresponden a 16 restricciones UNIQUE (las compuestas ocupan varias filas: UQ_REGLA_CUPO_VIGENCIA tiene 4 columnas; UQ_EXIST_SURT_FECHA tiene 3; UQ_PRECIO_DIARIO_COMB_FECHA, UQ_DISPENSADOR_MANGUERA, UQ_PRECIO_COMB_INICIO y UQ_REGLA_PRECIO_INICIO tienen 2).
SELECT c.table_name, c.constraint_name, cc.column_name, cc.position
FROM   user_constraints c
JOIN   user_cons_columns cc ON cc.constraint_name = c.constraint_name
WHERE  c.constraint_type = 'U'
ORDER  BY c.table_name, c.constraint_name, cc.position;

-- A-09 [Restricciones CHECK] Listar las restricciones CHECK definidas por el usuario (excluye los NOT NULL automaticos).
-- Esperado: 35 filas. Entre ellas CK_VENTA_TIPO_PRECIO, CK_VENTA_ORIGEN, CK_ALERTA_UNA_ANCLA, CK_COMBUSTIBLE_FAMILIA, CK_REGLA_BIDON_SUBV y CK_USUARIO_ASIGNACION.
SELECT table_name, constraint_name, search_condition
FROM   user_constraints
WHERE  constraint_type = 'C'
  AND  generated = 'USER NAME'
ORDER  BY table_name, constraint_name;

-- A-10 [Restricciones NOT NULL] Listar las columnas obligatorias (NOT NULL), incluidas las claves primarias.
-- Esperado: 142 filas: 29 columnas de clave primaria + 113 columnas NOT NULL adicionales.
SELECT table_name, column_name
FROM   user_tab_columns
WHERE  nullable = 'N'
  AND  table_name IN (SELECT table_name FROM user_tables)
ORDER  BY table_name, column_id;

-- A-11 [Estructura de columnas] Obtener tipos de datos, tamanos y nulabilidad para contrastar con el diccionario de datos.
-- Esperado: 186 filas, una por columna del diccionario de datos.
SELECT table_name, column_name, data_type,
       data_length, data_precision, data_scale, nullable
FROM   user_tab_columns
WHERE  table_name IN (SELECT table_name FROM user_tables)
ORDER  BY table_name, column_id;

-- A-12 [Columnas IDENTITY] Comprobar que los identificadores numericos se generan solos.
-- Esperado: 26 filas, todas con GENERATION_TYPE = BY DEFAULT. PERSONA, VEHICULO y CISTERNA no aparecen porque su clave es de texto.
SELECT table_name, column_name, generation_type
FROM   user_tab_identity_cols
ORDER  BY table_name;

-- A-13 [Estado de las restricciones] Comprobar que todas las restricciones estan habilitadas y validadas.
-- Esperado: 0 filas seleccionadas.
SELECT table_name, constraint_name, status, validated
FROM   user_constraints
WHERE  status <> 'ENABLED' OR validated <> 'VALIDATED';

-- A-14 [Indices unicos funcionales] Comprobar los indices que garantizan una sola regla abierta por combinacion.
-- Esperado: 4 filas, todas con UNIQUENESS = UNIQUE: UX_PRECIO_COMB_ABIERTO, UX_REGLA_BIDON_ABIERTA, UX_REGLA_CUPO_ABIERTA y UX_REGLA_PRECIO_ABIERTA (INDEX_TYPE de tipo funcion).
SELECT index_name, table_name, uniqueness, index_type
FROM   user_indexes
WHERE  index_name LIKE 'UX\_%' ESCAPE '\'
ORDER  BY index_name;


-- ############################################################
-- PARTE B. PRUEBAS DE INTEGRIDAD
-- ############################################################
-- SETUP: datos minimos validos (NO ejecutar COMMIT).
-- Los ID son >= 9001 y las cedulas empiezan con 'T-'. Las columnas IDENTITY
-- son BY DEFAULT, por eso se pueden indicar ID explicitos en estas pruebas.
-- ------------------------------------------------------------

-- PERSONA (comprador de prueba)
INSERT INTO PERSONA (CI, NOMBRE, APELLIDO) VALUES ('T-1001', 'Juan', 'Prueba');

-- PERSONA (conductor de prueba)
INSERT INTO PERSONA (CI, NOMBRE, APELLIDO) VALUES ('T-1002', 'Ana', 'Conductora');

-- PERSONA (sin cuenta de usuario)
INSERT INTO PERSONA (CI, NOMBRE, APELLIDO) VALUES ('T-1003', 'Luis', 'SinCuenta');

-- PERSONA (responsable de despacho de prueba)
INSERT INTO PERSONA (CI, NOMBRE, APELLIDO) VALUES ('T-1004', 'Rosa', 'Despachadora');

-- TIPO_VEHICULO
INSERT INTO TIPO_VEHICULO (ID_TIPO_VEHICULO, NOMBRE) VALUES (9001, 'AUTOMOVIL');

-- TIPO_SERVICIO
INSERT INTO TIPO_SERVICIO (ID_TIPO_SERVICIO, NOMBRE, TIPO) VALUES (9001, 'PARTICULAR', 'PRIVADO');

-- COMBUSTIBLE (grupo LIQUIDO)
INSERT INTO COMBUSTIBLE (ID_COMBUSTIBLE, TIPO, GRUPO, FAMILIA) VALUES (9001, 'COMBUSTIBLE PRUEBA LIQUIDO', 'LIQUIDO', 'GASOLINA');

-- COMBUSTIBLE (grupo GAS)
INSERT INTO COMBUSTIBLE (ID_COMBUSTIBLE, TIPO, GRUPO, FAMILIA) VALUES (9002, 'COMBUSTIBLE PRUEBA GAS', 'GAS', 'GNV');

-- ESTACION_SERVICIO
INSERT INTO ESTACION_SERVICIO (ID_ESTACION, NOMBRE, DIRECCION) VALUES (9001, 'Estacion de prueba', 'Calle de prueba');

-- SURTIDOR
INSERT INTO SURTIDOR (ID_SURTIDOR, ID_ESTACION, CAPACIDAD_MAXIMA) VALUES (9001, 9001, 50000);

-- DISPENSADOR
INSERT INTO DISPENSADOR (ID_DISPENSADOR, ID_SURTIDOR, ID_COMBUSTIBLE, NUMERO_MANGUERA)
VALUES (9001, 9001, 9001, 'M1');

-- PLANTA_ALMACENAMIENTO
INSERT INTO PLANTA_ALMACENAMIENTO (ID_PLANTA, NOMBRE, UBICACION, CAPACIDAD_MAXIMA)
VALUES (9001, 'Planta de prueba', 'Ubicacion de prueba', 100000);

-- EMPRESA_TRANSPORTE
INSERT INTO EMPRESA_TRANSPORTE (ID_EMPRESA, NOMBRE, NIT) VALUES (9001, 'Empresa de prueba', 'NIT-TEST-1');

-- CONDUCTOR
INSERT INTO CONDUCTOR (ID_CONDUCTOR, LICENCIA, CI) VALUES (9001, 'LIC-TEST-1', 'T-1002');

-- CISTERNA
INSERT INTO CISTERNA (PLACA_CISTERNA, ID_EMPRESA, ID_CONDUCTOR, CAPACIDAD_COMBUSTIBLE, UNIDAD_MEDIDA)
VALUES ('CIS-T01', 9001, 9001, 20000, 'LITRO');

-- VEHICULO (con RUAT)
INSERT INTO VEHICULO (PLACA_VEHICULO, CI, ID_TIPO_VEHICULO) VALUES ('TEST001', 'T-1001', 9001);

-- VEHICULO (sin RUAT, para pruebas de RUAT)
INSERT INTO VEHICULO (PLACA_VEHICULO, CI, ID_TIPO_VEHICULO) VALUES ('TEST002', 'T-1001', 9001);

-- RUAT (1:1 con TEST001)
INSERT INTO RUAT (ID_RUAT, PLACA_VEHICULO, MARCA, MODELO, ANIO, CAPACIDAD_TANQUE,
                  ID_TIPO_SERVICIO, CI_PROPIETARIO, ID_COMBUSTIBLE, CILINDRADA)
VALUES (9001, 'TEST001', 'MARCA X', 'MODELO X', 2020, 50, 9001, 'T-1001', 9001, 1600);

-- REGLA
INSERT INTO REGLA (ID_REGLA, NOMBRE) VALUES (9001, 'Regla de prueba');

-- REGLA_CUPO
INSERT INTO REGLA_CUPO (ID_REGLA_CUPO, ID_REGLA, ID_TIPO_VEHICULO, PERIODO_DIAS, CANTIDAD_MAXIMA,
                        FECHA_INICIO, ID_TIPO_SERVICIO, GRUPO)
VALUES (9001, 9001, 9001, 7, 30, DATE '2026-01-05', 9001, 'LIQUIDO');

-- REGLA_PRECIO
INSERT INTO REGLA_PRECIO (ID_REGLA_PRECIO, ID_REGLA, ID_COMBUSTIBLE, PRECIO_SUBVENCIONADO, FECHA_INICIO)
VALUES (9001, 9001, 9001, 3, DATE '2026-01-13');

-- PRECIO_DIARIO_REFERENCIA
INSERT INTO PRECIO_DIARIO_REFERENCIA (ID_PRECIO_DIARIO, ID_COMBUSTIBLE, FECHA, TIPO_CAMBIO_DOLAR,
                                      PRECIO_INTERNACIONAL_USD, PRECIO_INTERNACIONAL_BS)
VALUES (9001, 9001, DATE '2026-12-01', 6.96, 1.5, 10.4);

-- VENTA (subvencionada)
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9001, 9001, 'TEST001', 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, 'T-1001', NULL);

-- DESPACHO (por cisterna)
INSERT INTO DESPACHO (ID_DESPACHO, ID_PLANTA, PLACA_CISTERNA, ID_SURTIDOR, ID_COMBUSTIBLE, CANTIDAD)
VALUES (9001, 9001, 'CIS-T01', 9001, 9001, 5000);

-- AUDITORIA_GENERAL
INSERT INTO AUDITORIA_GENERAL (ID_AUDITORIA, CI, ACCION, ID_REGISTRO_AFECTADO, MODULO)
VALUES (9001, 'T-1001', 'INSERT', '9001', 'VENTA');

-- AUDITORIA_VENTA
INSERT INTO AUDITORIA_VENTA (ID_AUDITORIA_VENTA, ID_VENTA, ID_AUDITORIA) VALUES (9001, 9001, 9001);

-- ALERTA (de una venta)
INSERT INTO ALERTA (ID_ALERTA, ID_VENTA, TIPO_ALERTA) VALUES (9001, 9001, 'EXCESO_CARGA');

-- REGLA_BIDON (abierta)
INSERT INTO REGLA_BIDON (ID_REGLA_BIDON, ID_REGLA, PERIODO_DIAS, ESTADO_SUBVENCION, FECHA_INICIO,
                         CANTIDAD_TOPE, CANTIDAD_SUBVENCIONADA)
VALUES (9001, 9001, 7, 'ACTIVA', DATE '2026-01-05', 60, 20);

-- PRECIO_COMBUSTIBLE (abierto)
INSERT INTO PRECIO_COMBUSTIBLE (ID_PRECIO, ID_COMBUSTIBLE, PRECIO_COMPRA, FECHA_INICIO)
VALUES (9001, 9001, 2.5, DATE '2026-01-01');

-- EXISTENCIA_SURTIDOR
INSERT INTO EXISTENCIA_SURTIDOR (ID_EXISTENCIA, ID_SURTIDOR, ID_COMBUSTIBLE, CANTIDAD_DISPONIBLE, FECHA_ACTUALIZACION)
VALUES (9001, 9001, 9001, 100, TIMESTAMP '2026-12-01 00:00:00');

-- USUARIO_SISTEMA (cajero de la estacion de prueba)
INSERT INTO USUARIO_SISTEMA (ID_USUARIO, CI, NOMBRE_USUARIO, CLAVE_HASH, ROL, ID_ESTACION)
VALUES (9001, 'T-1002', 'cajero_prueba', 'HASH_DE_PRUEBA', 'CAJERO', 9001);

-- Verificacion rapida del setup (cada fila debe devolver 1):
SELECT 'VENTA' tabla, COUNT(*) FROM VENTA WHERE ID_VENTA = 9001
UNION ALL SELECT 'RUAT', COUNT(*) FROM RUAT WHERE ID_RUAT = 9001
UNION ALL SELECT 'ALERTA', COUNT(*) FROM ALERTA WHERE ID_ALERTA = 9001;


-- ============ PRUEBA DE CONTROL ============

-- P-01: Venta SUBVENCIONADO valida
-- Objetivo: Comprobar que una venta subvencionada con todos sus datos correctos si se registra.
-- Esperado: 1 fila insertada (1 row created).
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9002, 9001, 'TEST001', 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, 'T-1001', NULL);

-- P-02: Venta INTERNACIONAL sin regla de cupo
-- Objetivo: Comprobar que una venta internacional puede registrarse sin regla de cupo (persona sin cupo, chofer de vehiculo ajeno o gasolina premium).
-- Esperado: 1 fila insertada (1 row created).
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9003, 9001, 'TEST001', NULL, NULL, TIMESTAMP '2026-11-21 10:00:00',
        5, 'INTERNACIONAL', 1, 52, 10.4, 9001, 'T-1001', NULL);

-- P-03: Despacho por ducto (sin cisterna)
-- Objetivo: Comprobar que un despacho puede registrarse sin placa de cisterna.
-- Esperado: 1 fila insertada (1 row created).
INSERT INTO DESPACHO (ID_DESPACHO, ID_PLANTA, PLACA_CISTERNA, ID_SURTIDOR, ID_COMBUSTIBLE, CANTIDAD)
VALUES (9002, 9001, NULL, 9001, 9002, 1000);

-- P-04: Alerta de una persona
-- Objetivo: Comprobar que una alerta con una sola ancla (la persona) se registra.
-- Esperado: 1 fila insertada (1 row created).
INSERT INTO ALERTA (ID_ALERTA, CI, TIPO_ALERTA) VALUES (9002, 'T-1001', 'COMPRAS_SIMULTANEAS');

-- P-05: Venta en bidon subvencionada
-- Objetivo: Comprobar que una venta en bidon (sin vehiculo, con regla de bidon) se registra.
-- Esperado: 1 fila insertada (1 row created).
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9004, 9001, NULL, 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, 'T-1001', 9001);

-- P-06: Usuario SUPERVISOR_ANH sin estacion ni planta
-- Objetivo: Comprobar que un usuario de cobertura nacional se registra sin estacion ni planta.
-- Esperado: 1 fila insertada (1 row created).
INSERT INTO USUARIO_SISTEMA (ID_USUARIO, CI, NOMBRE_USUARIO, CLAVE_HASH, ROL)
VALUES (9002, 'T-1001', 'supervisor_prueba', 'HASH_DE_PRUEBA', 'SUPERVISOR_ANH');


-- P-07: Usuario RESP_DESPACHO con planta
-- Objetivo: Comprobar que un responsable de despacho se registra con planta y sin estacion.
-- Esperado: 1 fila insertada (1 row created).
INSERT INTO USUARIO_SISTEMA (ID_USUARIO, CI, NOMBRE_USUARIO, CLAVE_HASH, ROL, ID_PLANTA)
VALUES (9003, 'T-1004', 'despacho_prueba', 'HASH_DE_PRUEBA', 'RESP_DESPACHO', 9001);

-- P-08: Venta registrada por un usuario
-- Objetivo: Comprobar que VENTA acepta ID_USUARIO de un usuario existente (quien vendio).
-- Esperado: 1 fila insertada (1 row created).
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON, ID_USUARIO)
VALUES (9005, 9001, 'TEST001', 9001, 9001, TIMESTAMP '2026-11-21 11:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, 'T-1001', NULL, 9001);

-- P-09: Despacho registrado por un usuario
-- Objetivo: Comprobar que DESPACHO acepta ID_USUARIO de un usuario existente (quien despacho).
-- Esperado: 1 fila insertada (1 row created).
INSERT INTO DESPACHO (ID_DESPACHO, ID_PLANTA, PLACA_CISTERNA, ID_SURTIDOR, ID_COMBUSTIBLE, CANTIDAD, ID_USUARIO)
VALUES (9003, 9001, NULL, 9001, 9002, 500, 9003);


-- ============ INTEGRIDAD REFERENCIAL ============

-- I-01: Venta con comprador inexistente
-- Objetivo: VENTA.CI_COMPRADOR solo acepta cedulas de PERSONA.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_VENTA_COMPRADOR) violated - parent key not found.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9101, 9001, 'TEST001', 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, 'NO-EXISTE', NULL);

-- I-02: Venta con vehiculo inexistente
-- Objetivo: VENTA.PLACA_VEHICULO solo acepta placas de VEHICULO.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_VENTA_VEHICULO) violated - parent key not found.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9102, 9001, 'NOEXISTE', 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, 'T-1001', NULL);

-- I-03: Venta con dispensador inexistente
-- Objetivo: VENTA.ID_DISPENSADOR referencia un dispensador real (de el se obtiene el combustible).
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_VENTA_DISPENSADOR) violated - parent key not found.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9103, 99999, 'TEST001', 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, 'T-1001', NULL);

-- I-04: Venta con regla de cupo inexistente
-- Objetivo: VENTA.ID_REGLA_CUPO referencia una regla de cupo real.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_VENTA_REGLA_CUPO) violated - parent key not found.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9104, 9001, 'TEST001', 99999, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, 'T-1001', NULL);

-- I-05: Venta con regla de precio inexistente
-- Objetivo: VENTA.ID_REGLA_PRECIO referencia una regla de precio real.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_VENTA_REGLA_PRECIO) violated - parent key not found.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9105, 9001, 'TEST001', 9001, 99999, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, 'T-1001', NULL);

-- I-06: Venta con precio diario inexistente
-- Objetivo: VENTA.ID_PRECIO_DIARIO referencia una referencia diaria real.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_VENTA_PRECIO_DIARIO) violated - parent key not found.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9106, 9001, 'TEST001', 9001, NULL, TIMESTAMP '2026-11-21 10:00:00',
        5, 'INTERNACIONAL', 1, 52, 10.4, 99999, 'T-1001', NULL);

-- I-07: RUAT con placa inexistente en VEHICULO
-- Objetivo: RUAT.PLACA_VEHICULO referencia un vehiculo registrado.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_RUAT_VEHICULO) violated - parent key not found.
INSERT INTO RUAT (ID_RUAT, PLACA_VEHICULO, MARCA, MODELO, CAPACIDAD_TANQUE, ID_TIPO_SERVICIO, CI_PROPIETARIO, ID_COMBUSTIBLE)
VALUES (9107, 'NOEXISTE', 'MARCA Y', 'MODELO Y', 40, 9001, 'T-1001', 9001);

-- I-08: RUAT con propietario inexistente
-- Objetivo: RUAT.CI_PROPIETARIO referencia una persona registrada.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_RUAT_PERSONA) violated - parent key not found.
INSERT INTO RUAT (ID_RUAT, PLACA_VEHICULO, MARCA, MODELO, CAPACIDAD_TANQUE, ID_TIPO_SERVICIO, CI_PROPIETARIO, ID_COMBUSTIBLE)
VALUES (9108, 'TEST002', 'MARCA Y', 'MODELO Y', 40, 9001, 'NO-EXISTE', 9001);

-- I-09: RUAT con combustible inexistente
-- Objetivo: RUAT.ID_COMBUSTIBLE referencia un combustible registrado.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_RUAT_COMBUSTIBLE) violated - parent key not found.
INSERT INTO RUAT (ID_RUAT, PLACA_VEHICULO, MARCA, MODELO, CAPACIDAD_TANQUE, ID_TIPO_SERVICIO, CI_PROPIETARIO, ID_COMBUSTIBLE)
VALUES (9109, 'TEST002', 'MARCA Y', 'MODELO Y', 40, 9001, 'T-1001', 99999);

-- I-10: Dispensador con combustible inexistente
-- Objetivo: DISPENSADOR.ID_COMBUSTIBLE solo acepta combustibles existentes.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_DISPENSADOR_COMB) violated - parent key not found.
INSERT INTO DISPENSADOR (ID_DISPENSADOR, ID_SURTIDOR, ID_COMBUSTIBLE, NUMERO_MANGUERA)
VALUES (9110, 9001, 99999, 'M2');

-- I-11: Regla de precio con combustible inexistente
-- Objetivo: REGLA_PRECIO.ID_COMBUSTIBLE referencia un combustible registrado.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_REGLA_PRECIO_COMB) violated - parent key not found.
INSERT INTO REGLA_PRECIO (ID_REGLA_PRECIO, ID_REGLA, ID_COMBUSTIBLE, PRECIO_SUBVENCIONADO, FECHA_INICIO)
VALUES (9111, 9001, 99999, 3, DATE '2026-01-13');

-- I-12: Regla de cupo con tipo de servicio inexistente
-- Objetivo: REGLA_CUPO.ID_TIPO_SERVICIO referencia un tipo de servicio registrado.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_REGLA_CUPO_TIPO_SERV) violated - parent key not found.
INSERT INTO REGLA_CUPO (ID_REGLA_CUPO, ID_REGLA, ID_TIPO_VEHICULO, PERIODO_DIAS, CANTIDAD_MAXIMA, FECHA_INICIO, ID_TIPO_SERVICIO, GRUPO)
VALUES (9112, 9001, 9001, 7, 30, DATE '2026-02-02', 99999, 'LIQUIDO');

-- I-13: Conductor con persona inexistente
-- Objetivo: CONDUCTOR.CI referencia una persona registrada.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_CONDUCTOR_PERSONA) violated - parent key not found.
INSERT INTO CONDUCTOR (ID_CONDUCTOR, LICENCIA, CI) VALUES (9113, 'LIC-TEST-2', 'NO-EXISTE');

-- I-14: Cisterna con conductor inexistente
-- Objetivo: CISTERNA.ID_CONDUCTOR referencia un conductor registrado.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_CISTERNA_CONDUCTOR) violated - parent key not found.
INSERT INTO CISTERNA (PLACA_CISTERNA, ID_EMPRESA, ID_CONDUCTOR, CAPACIDAD_COMBUSTIBLE, UNIDAD_MEDIDA)
VALUES ('CIS-T02', 9001, 99999, 20000, 'LITRO');

-- I-15: Despacho con cisterna inexistente
-- Objetivo: Si se indica una placa de cisterna, debe existir.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_DESPACHO_CISTERNA) violated - parent key not found.
INSERT INTO DESPACHO (ID_DESPACHO, ID_PLANTA, PLACA_CISTERNA, ID_SURTIDOR, ID_COMBUSTIBLE, CANTIDAD)
VALUES (9115, 9001, 'NOEXISTE', 9001, 9001, 1000);

-- I-16: Auditoria de venta sin auditoria general existente
-- Objetivo: AUDITORIA_VENTA solo se asocia a un registro de AUDITORIA_GENERAL.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_AUD_VENTA_AUD) violated - parent key not found.
INSERT INTO AUDITORIA_VENTA (ID_AUDITORIA_VENTA, ID_VENTA, ID_AUDITORIA) VALUES (9116, 9001, 99999);

-- I-17: Alerta con persona inexistente
-- Objetivo: ALERTA.CI referencia una persona registrada.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_ALERTA_PERSONA) violated - parent key not found.
INSERT INTO ALERTA (ID_ALERTA, CI, TIPO_ALERTA) VALUES (9117, 'NO-EXISTE', 'COMPRAS_SIMULTANEAS');

-- I-19: Venta en bidon con regla de bidon inexistente
-- Objetivo: VENTA.ID_REGLA_BIDON referencia una regla de bidon real.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_VENTA_REGLA_BIDON) violated - parent key not found.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9119, 9001, NULL, 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, 'T-1001', 99999);

-- I-20: Usuario con persona inexistente
-- Objetivo: USUARIO_SISTEMA.CI referencia una persona registrada.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_USUARIO_PERSONA) violated - parent key not found.
INSERT INTO USUARIO_SISTEMA (ID_USUARIO, CI, NOMBRE_USUARIO, CLAVE_HASH, ROL)
VALUES (9120, 'NO-EXISTE', 'usuario_fantasma', 'HASH_DE_PRUEBA', 'SUPERVISOR_ANH');

-- I-21: Cajero con estacion inexistente
-- Objetivo: USUARIO_SISTEMA.ID_ESTACION referencia una estacion registrada.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_USUARIO_ESTACION) violated - parent key not found.
INSERT INTO USUARIO_SISTEMA (ID_USUARIO, CI, NOMBRE_USUARIO, CLAVE_HASH, ROL, ID_ESTACION)
VALUES (9121, 'T-1003', 'cajero_sin_estacion', 'HASH_DE_PRUEBA', 'CAJERO', 99999);

-- I-22: Regla de bidon con regla inexistente
-- Objetivo: REGLA_BIDON.ID_REGLA referencia una regla registrada.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_REGLA_BIDON_REGLA) violated - parent key not found.
INSERT INTO REGLA_BIDON (ID_REGLA_BIDON, ID_REGLA, PERIODO_DIAS, FECHA_INICIO, FECHA_FIN, CANTIDAD_TOPE, CANTIDAD_SUBVENCIONADA)
VALUES (9122, 99999, 7, DATE '2025-01-01', DATE '2025-12-31', 60, 20);

-- I-18: Existencia en surtidor con combustible inexistente
-- Objetivo: EXISTENCIA_SURTIDOR.ID_COMBUSTIBLE referencia un combustible registrado.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_EXIST_SURT_COMB) violated - parent key not found.
INSERT INTO EXISTENCIA_SURTIDOR (ID_EXISTENCIA, ID_SURTIDOR, ID_COMBUSTIBLE, CANTIDAD_DISPONIBLE)
VALUES (9118, 9001, 99999, 500);


-- I-23: Venta con usuario inexistente
-- Objetivo: VENTA.ID_USUARIO solo acepta usuarios registrados.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_VENTA_USUARIO) violated - parent key not found.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON, ID_USUARIO)
VALUES (9123, 9001, 'TEST001', 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, 'T-1001', NULL, 99999);

-- I-24: Despacho con usuario inexistente
-- Objetivo: DESPACHO.ID_USUARIO solo acepta usuarios registrados.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_DESPACHO_USUARIO) violated - parent key not found.
INSERT INTO DESPACHO (ID_DESPACHO, ID_PLANTA, PLACA_CISTERNA, ID_SURTIDOR, ID_COMBUSTIBLE, CANTIDAD, ID_USUARIO)
VALUES (9124, 9001, NULL, 9001, 9002, 1000, 99999);

-- I-25: Responsable de despacho con planta inexistente
-- Objetivo: USUARIO_SISTEMA.ID_PLANTA referencia una planta registrada.
-- Esperado: ORA-02291: integrity constraint (ESQUEMA.FK_USUARIO_PLANTA) violated - parent key not found.
INSERT INTO USUARIO_SISTEMA (ID_USUARIO, CI, NOMBRE_USUARIO, CLAVE_HASH, ROL, ID_PLANTA)
VALUES (9125, 'T-1003', 'despacho_sin_planta_real', 'HASH_DE_PRUEBA', 'RESP_DESPACHO', 99999);


-- ============ RESTRICCIONES NOT NULL ============

-- N-01: Venta sin comprador
-- Objetivo: VENTA.CI_COMPRADOR es obligatorio.
-- Esperado: ORA-01400: cannot insert NULL into ("ESQUEMA"."VENTA"."CI_COMPRADOR").
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9201, 9001, 'TEST001', 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, NULL, NULL);

-- N-02: Venta sin dispensador
-- Objetivo: VENTA.ID_DISPENSADOR es obligatorio.
-- Esperado: ORA-01400: cannot insert NULL into ("ESQUEMA"."VENTA"."ID_DISPENSADOR").
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9202, NULL, 'TEST001', 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, 'T-1001', NULL);

-- N-03: Dispensador sin combustible
-- Objetivo: DISPENSADOR.ID_COMBUSTIBLE es obligatorio.
-- Esperado: ORA-01400: cannot insert NULL into ("ESQUEMA"."DISPENSADOR"."ID_COMBUSTIBLE").
INSERT INTO DISPENSADOR (ID_DISPENSADOR, ID_SURTIDOR, ID_COMBUSTIBLE, NUMERO_MANGUERA)
VALUES (9203, 9001, NULL, 'M3');

-- N-04: RUAT sin capacidad de tanque
-- Objetivo: RUAT.CAPACIDAD_TANQUE es obligatorio (se usa para el cupo).
-- Esperado: ORA-01400: cannot insert NULL into ("ESQUEMA"."RUAT"."CAPACIDAD_TANQUE").
INSERT INTO RUAT (ID_RUAT, PLACA_VEHICULO, MARCA, MODELO, CAPACIDAD_TANQUE, ID_TIPO_SERVICIO, CI_PROPIETARIO, ID_COMBUSTIBLE)
VALUES (9204, 'TEST002', 'MARCA Y', 'MODELO Y', NULL, 9001, 'T-1001', 9001);

-- N-05: Auditoria de venta sin auditoria general
-- Objetivo: AUDITORIA_VENTA.ID_AUDITORIA es obligatorio.
-- Esperado: ORA-01400: cannot insert NULL into ("ESQUEMA"."AUDITORIA_VENTA"."ID_AUDITORIA").
INSERT INTO AUDITORIA_VENTA (ID_AUDITORIA_VENTA, ID_VENTA, ID_AUDITORIA) VALUES (9205, 9001, NULL);

-- N-06: Combustible sin grupo
-- Objetivo: COMBUSTIBLE.GRUPO es obligatorio.
-- Esperado: ORA-01400: cannot insert NULL into ("ESQUEMA"."COMBUSTIBLE"."GRUPO").
INSERT INTO COMBUSTIBLE (ID_COMBUSTIBLE, TIPO, GRUPO, FAMILIA) VALUES (9206, 'COMBUSTIBLE SIN GRUPO', NULL, 'GASOLINA');

-- N-07: Combustible sin familia
-- Objetivo: COMBUSTIBLE.FAMILIA es obligatorio.
-- Esperado: ORA-01400: cannot insert NULL into ("ESQUEMA"."COMBUSTIBLE"."FAMILIA").
INSERT INTO COMBUSTIBLE (ID_COMBUSTIBLE, TIPO, GRUPO, FAMILIA) VALUES (9207, 'COMBUSTIBLE SIN FAMILIA', 'LIQUIDO', NULL);

-- N-08: Usuario sin clave cifrada
-- Objetivo: USUARIO_SISTEMA.CLAVE_HASH es obligatorio.
-- Esperado: ORA-01400: cannot insert NULL into ("ESQUEMA"."USUARIO_SISTEMA"."CLAVE_HASH").
INSERT INTO USUARIO_SISTEMA (ID_USUARIO, CI, NOMBRE_USUARIO, CLAVE_HASH, ROL)
VALUES (9208, 'T-1003', 'usuario_sin_clave', NULL, 'SUPERVISOR_ANH');

-- N-09: Venta en bidon sin comprador
-- Objetivo: En una venta en bidon el comprador es obligatorio (no hay vehiculo que lo identifique).
-- Esperado: ORA-01400: cannot insert NULL into ("ESQUEMA"."VENTA"."CI_COMPRADOR").
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9209, 9001, NULL, 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, NULL, 9001);


-- ============ RESTRICCIONES UNIQUE ============

-- U-01: Dos registros RUAT para la misma placa
-- Objetivo: UNIQUE sobre RUAT.PLACA_VEHICULO (relacion 1:1).
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UQ_RUAT_PLACA) violated.
INSERT INTO RUAT (ID_RUAT, PLACA_VEHICULO, MARCA, MODELO, CAPACIDAD_TANQUE, ID_TIPO_SERVICIO, CI_PROPIETARIO, ID_COMBUSTIBLE)
VALUES (9301, 'TEST001', 'OTRA MARCA', 'OTRO MODELO', 40, 9001, 'T-1001', 9001);

-- U-02: Combustible con el mismo tipo
-- Objetivo: UNIQUE sobre COMBUSTIBLE.TIPO.
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UQ_COMBUSTIBLE_TIPO) violated.
INSERT INTO COMBUSTIBLE (ID_COMBUSTIBLE, TIPO, GRUPO, FAMILIA) VALUES (9302, 'COMBUSTIBLE PRUEBA LIQUIDO', 'LIQUIDO', 'GASOLINA');

-- U-03: Dos precios de referencia para el mismo combustible y fecha
-- Objetivo: UNIQUE (ID_COMBUSTIBLE, FECHA).
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UQ_PRECIO_DIARIO_COMB_FECHA) violated.
INSERT INTO PRECIO_DIARIO_REFERENCIA (ID_PRECIO_DIARIO, ID_COMBUSTIBLE, FECHA, TIPO_CAMBIO_DOLAR, PRECIO_INTERNACIONAL_USD, PRECIO_INTERNACIONAL_BS)
VALUES (9303, 9001, DATE '2026-12-01', 6.96, 1.5, 10.4);

-- U-04: Regla de cupo repetida para el mismo vehiculo, servicio, grupo e inicio
-- Objetivo: UNIQUE (ID_TIPO_VEHICULO, ID_TIPO_SERVICIO, GRUPO, FECHA_INICIO).
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UQ_REGLA_CUPO_VIGENCIA) violated.
INSERT INTO REGLA_CUPO (ID_REGLA_CUPO, ID_REGLA, ID_TIPO_VEHICULO, PERIODO_DIAS, CANTIDAD_MAXIMA, FECHA_INICIO, FECHA_FIN, ID_TIPO_SERVICIO, GRUPO)
VALUES (9304, 9001, 9001, 7, 40, DATE '2026-01-05', DATE '2026-02-01', 9001, 'LIQUIDO');

-- U-05: NIT duplicado
-- Objetivo: UNIQUE sobre EMPRESA_TRANSPORTE.NIT.
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UQ_EMPRESA_NIT) violated.
INSERT INTO EMPRESA_TRANSPORTE (ID_EMPRESA, NOMBRE, NIT) VALUES (9305, 'Otra empresa', 'NIT-TEST-1');

-- U-06: Licencia duplicada
-- Objetivo: UNIQUE sobre CONDUCTOR.LICENCIA.
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UQ_CONDUCTOR_LICENCIA) violated.
INSERT INTO CONDUCTOR (ID_CONDUCTOR, LICENCIA, CI) VALUES (9306, 'LIC-TEST-1', 'T-1001');

-- U-07: Manguera repetida en el mismo surtidor
-- Objetivo: UNIQUE (ID_SURTIDOR, NUMERO_MANGUERA).
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UQ_DISPENSADOR_MANGUERA) violated.
INSERT INTO DISPENSADOR (ID_DISPENSADOR, ID_SURTIDOR, ID_COMBUSTIBLE, NUMERO_MANGUERA)
VALUES (9307, 9001, 9001, 'M1');

-- U-09: Nombre de usuario repetido
-- Objetivo: UNIQUE sobre USUARIO_SISTEMA.NOMBRE_USUARIO.
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UQ_USUARIO_NOMBRE) violated.
INSERT INTO USUARIO_SISTEMA (ID_USUARIO, CI, NOMBRE_USUARIO, CLAVE_HASH, ROL)
VALUES (9309, 'T-1003', 'cajero_prueba', 'HASH_DE_PRUEBA', 'SUPERVISOR_ANH');

-- U-10: Segunda cuenta para la misma persona
-- Objetivo: UNIQUE sobre USUARIO_SISTEMA.CI (relacion 0..1 con PERSONA).
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UQ_USUARIO_CI) violated.
INSERT INTO USUARIO_SISTEMA (ID_USUARIO, CI, NOMBRE_USUARIO, CLAVE_HASH, ROL)
VALUES (9310, 'T-1002', 'otro_usuario', 'HASH_DE_PRUEBA', 'SUPERVISOR_ANH');

-- U-11: Dos precios de compra con el mismo combustible e inicio
-- Objetivo: UNIQUE (ID_COMBUSTIBLE, FECHA_INICIO) en PRECIO_COMBUSTIBLE.
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UQ_PRECIO_COMB_INICIO) violated.
INSERT INTO PRECIO_COMBUSTIBLE (ID_PRECIO, ID_COMBUSTIBLE, PRECIO_COMPRA, FECHA_INICIO, FECHA_FIN)
VALUES (9311, 9001, 2.8, DATE '2026-01-01', DATE '2026-03-01');

-- U-12: Dos reglas de precio con el mismo combustible e inicio
-- Objetivo: UNIQUE (ID_COMBUSTIBLE, FECHA_INICIO) en REGLA_PRECIO.
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UQ_REGLA_PRECIO_INICIO) violated.
INSERT INTO REGLA_PRECIO (ID_REGLA_PRECIO, ID_REGLA, ID_COMBUSTIBLE, PRECIO_SUBVENCIONADO, FECHA_INICIO, FECHA_FIN)
VALUES (9312, 9001, 9001, 3.5, DATE '2026-01-13', DATE '2026-02-01');

-- U-13: Dos mediciones del mismo surtidor, combustible y fecha
-- Objetivo: UNIQUE (ID_SURTIDOR, ID_COMBUSTIBLE, FECHA_ACTUALIZACION).
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UQ_EXIST_SURT_FECHA) violated.
INSERT INTO EXISTENCIA_SURTIDOR (ID_EXISTENCIA, ID_SURTIDOR, ID_COMBUSTIBLE, CANTIDAD_DISPONIBLE, FECHA_ACTUALIZACION)
VALUES (9313, 9001, 9001, 120, TIMESTAMP '2026-12-01 00:00:00');

-- U-14: Dos reglas de precio abiertas para el mismo combustible
-- Objetivo: Indice unico funcional: una sola REGLA_PRECIO sin FECHA_FIN por combustible.
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UX_REGLA_PRECIO_ABIERTA) violated.
INSERT INTO REGLA_PRECIO (ID_REGLA_PRECIO, ID_REGLA, ID_COMBUSTIBLE, PRECIO_SUBVENCIONADO, FECHA_INICIO)
VALUES (9314, 9001, 9001, 3.5, DATE '2026-06-01');

-- U-15: Dos reglas de cupo abiertas para la misma combinacion
-- Objetivo: Indice unico funcional: una sola REGLA_CUPO sin FECHA_FIN por tipo de vehiculo, servicio y grupo.
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UX_REGLA_CUPO_ABIERTA) violated.
INSERT INTO REGLA_CUPO (ID_REGLA_CUPO, ID_REGLA, ID_TIPO_VEHICULO, PERIODO_DIAS, CANTIDAD_MAXIMA, FECHA_INICIO, ID_TIPO_SERVICIO, GRUPO)
VALUES (9315, 9001, 9001, 7, 40, DATE '2026-06-01', 9001, 'LIQUIDO');

-- U-16: Dos reglas de bidon abiertas
-- Objetivo: Indice unico funcional: una sola REGLA_BIDON sin FECHA_FIN.
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UX_REGLA_BIDON_ABIERTA) violated.
INSERT INTO REGLA_BIDON (ID_REGLA_BIDON, ID_REGLA, PERIODO_DIAS, FECHA_INICIO, CANTIDAD_TOPE, CANTIDAD_SUBVENCIONADA)
VALUES (9316, 9001, 7, DATE '2026-06-01', 80, 30);

-- U-17: Dos precios de compra abiertos para el mismo combustible
-- Objetivo: Indice unico funcional: un solo PRECIO_COMBUSTIBLE sin FECHA_FIN por combustible.
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UX_PRECIO_COMB_ABIERTO) violated.
INSERT INTO PRECIO_COMBUSTIBLE (ID_PRECIO, ID_COMBUSTIBLE, PRECIO_COMPRA, FECHA_INICIO)
VALUES (9317, 9001, 2.9, DATE '2026-06-01');

-- U-08: Dos detalles de auditoria para el mismo registro general
-- Objetivo: UNIQUE sobre AUDITORIA_VENTA.ID_AUDITORIA (relacion 1:1).
-- Esperado: ORA-00001: unique constraint (ESQUEMA.UQ_AUD_VENTA_AUDITORIA) violated.
INSERT INTO AUDITORIA_VENTA (ID_AUDITORIA_VENTA, ID_VENTA, ID_AUDITORIA) VALUES (9308, 9001, 9001);


-- ============ RESTRICCIONES CHECK ============

-- K-01: Grupo de combustible no permitido
-- Objetivo: CHECK (GRUPO IN ('LIQUIDO','GAS')). El valor SOLIDO tambien incumple CK_COMBUSTIBLE_FAMILIA y Oracle informa una de las dos; en la ejecucion real informo CK_COMBUSTIBLE_FAMILIA.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_COMBUSTIBLE_FAMILIA) violated.
INSERT INTO COMBUSTIBLE (ID_COMBUSTIBLE, TIPO, GRUPO, FAMILIA) VALUES (9401, 'COMBUSTIBLE GRUPO MALO', 'SOLIDO', 'GASOLINA');

-- K-02: Tipo de servicio no permitido
-- Objetivo: CHECK (TIPO IN ('PUBLICO','PRIVADO')).
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_TIPO_SERVICIO_TIPO) violated.
INSERT INTO TIPO_SERVICIO (ID_TIPO_SERVICIO, NOMBRE, TIPO) VALUES (9402, 'SERVICIO MALO', 'OTRO');

-- K-03: Regla de cupo con periodo cero
-- Objetivo: CHECK (PERIODO_DIAS > 0).
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_REGLA_CUPO_PERIODO) violated.
INSERT INTO REGLA_CUPO (ID_REGLA_CUPO, ID_REGLA, ID_TIPO_VEHICULO, PERIODO_DIAS, CANTIDAD_MAXIMA, FECHA_INICIO, FECHA_FIN, ID_TIPO_SERVICIO, GRUPO)
VALUES (9403, 9001, 9001, 0, 30, DATE '2026-03-02', DATE '2026-03-08', 9001, 'LIQUIDO');

-- K-04: Regla de cupo con cantidad cero
-- Objetivo: CHECK (CANTIDAD_MAXIMA > 0).
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_REGLA_CUPO_CANTIDAD) violated.
INSERT INTO REGLA_CUPO (ID_REGLA_CUPO, ID_REGLA, ID_TIPO_VEHICULO, PERIODO_DIAS, CANTIDAD_MAXIMA, FECHA_INICIO, FECHA_FIN, ID_TIPO_SERVICIO, GRUPO)
VALUES (9404, 9001, 9001, 7, 0, DATE '2026-03-09', DATE '2026-03-15', 9001, 'LIQUIDO');

-- K-05: Venta con cantidad cero
-- Objetivo: CHECK (CANTIDAD > 0).
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_VENTA_CANTIDAD) violated.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9405, 9001, 'TEST001', 9001, NULL, TIMESTAMP '2026-11-21 10:00:00',
        0, 'INTERNACIONAL', 1, 0, 10.4, 9001, 'T-1001', NULL);

-- K-06: Huella verificada con valor no permitido
-- Objetivo: CHECK (HUELLA_VERIFICADA IN (0,1)).
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_VENTA_HUELLA) violated.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9406, 9001, 'TEST001', 9001, NULL, TIMESTAMP '2026-11-21 10:00:00',
        5, 'INTERNACIONAL', 2, 52, 10.4, 9001, 'T-1001', NULL);

-- K-07: Venta subvencionada sin regla de cupo
-- Objetivo: CK_VENTA_TIPO_PRECIO: SUBVENCIONADO exige ID_REGLA_CUPO.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_VENTA_TIPO_PRECIO) violated.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9407, 9001, 'TEST001', NULL, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, 'T-1001', NULL);

-- K-08: Venta subvencionada con huella no verificada
-- Objetivo: CK_VENTA_TIPO_PRECIO: SUBVENCIONADO exige huella verificada.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_VENTA_TIPO_PRECIO) violated.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9408, 9001, 'TEST001', 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 0, 30, 3, NULL, 'T-1001', NULL);

-- K-09: Venta internacional con regla de precio subvencionado
-- Objetivo: CK_VENTA_TIPO_PRECIO: INTERNACIONAL no usa ID_REGLA_PRECIO.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_VENTA_TIPO_PRECIO) violated.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9409, 9001, 'TEST001', 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        5, 'INTERNACIONAL', 1, 52, 10.4, 9001, 'T-1001', NULL);

-- K-10: Venta internacional sin precio diario
-- Objetivo: CK_VENTA_TIPO_PRECIO: INTERNACIONAL exige ID_PRECIO_DIARIO.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_VENTA_TIPO_PRECIO) violated.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9410, 9001, 'TEST001', 9001, NULL, TIMESTAMP '2026-11-21 10:00:00',
        5, 'INTERNACIONAL', 1, 52, 10.4, NULL, 'T-1001', NULL);

-- K-11: Tipo de precio no permitido
-- Objetivo: CK_VENTA_TIPO_PRECIO: solo SUBVENCIONADO o INTERNACIONAL.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_VENTA_TIPO_PRECIO) violated.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9411, 9001, 'TEST001', 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'OTRO', 1, 30, 3, NULL, 'T-1001', NULL);

-- K-12: Alerta sin ninguna ancla
-- Objetivo: CK_ALERTA_UNA_ANCLA: debe haber exactamente una.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_ALERTA_UNA_ANCLA) violated.
INSERT INTO ALERTA (ID_ALERTA, TIPO_ALERTA) VALUES (9412, 'SIN ANCLA');

-- K-13: Alerta con dos anclas
-- Objetivo: CK_ALERTA_UNA_ANCLA: no puede haber dos.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_ALERTA_UNA_ANCLA) violated.
INSERT INTO ALERTA (ID_ALERTA, ID_VENTA, CI, TIPO_ALERTA) VALUES (9413, 9001, 'T-1001', 'DOS ANCLAS');

-- K-14: Unidad de cisterna no permitida
-- Objetivo: CHECK (UNIDAD_MEDIDA IN ('LITRO','M3')).
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_CISTERNA_UNIDAD) violated.
INSERT INTO CISTERNA (PLACA_CISTERNA, ID_EMPRESA, ID_CONDUCTOR, CAPACIDAD_COMBUSTIBLE, UNIDAD_MEDIDA)
VALUES ('CIS-T03', 9001, 9001, 20000, 'GALON');

-- K-15: Despacho con cantidad negativa
-- Objetivo: CHECK (CANTIDAD > 0).
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_DESPACHO_CANTIDAD) violated.
INSERT INTO DESPACHO (ID_DESPACHO, ID_PLANTA, PLACA_CISTERNA, ID_SURTIDOR, ID_COMBUSTIBLE, CANTIDAD)
VALUES (9415, 9001, 'CIS-T01', 9001, 9001, -5);

-- K-16: Regla de precio con fecha de fin anterior al inicio
-- Objetivo: CHECK (FECHA_FIN IS NULL OR FECHA_FIN >= FECHA_INICIO).
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_REGLA_PRECIO_FECHAS) violated.
INSERT INTO REGLA_PRECIO (ID_REGLA_PRECIO, ID_REGLA, ID_COMBUSTIBLE, PRECIO_SUBVENCIONADO, FECHA_INICIO, FECHA_FIN)
VALUES (9416, 9001, 9001, 3, DATE '2026-06-01', DATE '2026-05-01');

-- K-17: Familia GNV con grupo LIQUIDO
-- Objetivo: CK_COMBUSTIBLE_FAMILIA: GNV solo es compatible con el grupo GAS.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_COMBUSTIBLE_FAMILIA) violated.
INSERT INTO COMBUSTIBLE (ID_COMBUSTIBLE, TIPO, GRUPO, FAMILIA) VALUES (9417, 'GNV INCOHERENTE', 'LIQUIDO', 'GNV');

-- K-18: Familia GASOLINA con grupo GAS
-- Objetivo: CK_COMBUSTIBLE_FAMILIA: GASOLINA y DIESEL solo son compatibles con el grupo LIQUIDO.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_COMBUSTIBLE_FAMILIA) violated.
INSERT INTO COMBUSTIBLE (ID_COMBUSTIBLE, TIPO, GRUPO, FAMILIA) VALUES (9418, 'GASOLINA INCOHERENTE', 'GAS', 'GASOLINA');

-- K-19: Venta sin vehiculo ni bidon
-- Objetivo: CK_VENTA_ORIGEN: debe haber exactamente un origen de la carga.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_VENTA_ORIGEN) violated.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9419, 9001, NULL, 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, 'T-1001', NULL);

-- K-20: Venta con vehiculo y bidon a la vez
-- Objetivo: CK_VENTA_ORIGEN: no pueden estar los dos.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_VENTA_ORIGEN) violated.
INSERT INTO VENTA (ID_VENTA, ID_DISPENSADOR, PLACA_VEHICULO, ID_REGLA_CUPO, ID_REGLA_PRECIO, FECHA_HORA, CANTIDAD, TIPO_PRECIO, HUELLA_VERIFICADA, MONTO_TOTAL, PRECIO_UNITARIO, ID_PRECIO_DIARIO, CI_COMPRADOR, ID_REGLA_BIDON)
VALUES (9420, 9001, 'TEST001', 9001, 9001, TIMESTAMP '2026-11-21 10:00:00',
        10, 'SUBVENCIONADO', 1, 30, 3, NULL, 'T-1001', 9001);

-- K-21: Regla de bidon con cantidad subvencionada mayor al tope
-- Objetivo: CHECK (0 < CANTIDAD_SUBVENCIONADA <= CANTIDAD_TOPE).
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_REGLA_BIDON_SUBV) violated.
INSERT INTO REGLA_BIDON (ID_REGLA_BIDON, ID_REGLA, PERIODO_DIAS, FECHA_INICIO, FECHA_FIN, CANTIDAD_TOPE, CANTIDAD_SUBVENCIONADA)
VALUES (9421, 9001, 7, DATE '2025-01-01', DATE '2025-12-31', 60, 80);

-- K-22: Estado de subvencion de bidon no permitido
-- Objetivo: CHECK (ESTADO_SUBVENCION IN ('ACTIVA','INACTIVA')).
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_REGLA_BIDON_ESTADO) violated.
INSERT INTO REGLA_BIDON (ID_REGLA_BIDON, ID_REGLA, PERIODO_DIAS, ESTADO_SUBVENCION, FECHA_INICIO, FECHA_FIN, CANTIDAD_TOPE, CANTIDAD_SUBVENCIONADA)
VALUES (9422, 9001, 7, 'PAUSADA', DATE '2025-01-01', DATE '2025-12-31', 60, 20);

-- K-23: Regla de bidon con periodo cero
-- Objetivo: CHECK (PERIODO_DIAS > 0).
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_REGLA_BIDON_PERIODO) violated.
INSERT INTO REGLA_BIDON (ID_REGLA_BIDON, ID_REGLA, PERIODO_DIAS, FECHA_INICIO, FECHA_FIN, CANTIDAD_TOPE, CANTIDAD_SUBVENCIONADA)
VALUES (9423, 9001, 0, DATE '2025-01-01', DATE '2025-12-31', 60, 20);

-- K-24: Usuario con rol no permitido
-- Objetivo: CHECK (ROL IN ('ADMIN_SISTEMA','SUPERVISOR_ANH','ADMIN_ESTACION','CAJERO','RESP_DESPACHO','AUDITOR')).
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_USUARIO_ROL) violated.
INSERT INTO USUARIO_SISTEMA (ID_USUARIO, CI, NOMBRE_USUARIO, CLAVE_HASH, ROL)
VALUES (9424, 'T-1003', 'usuario_rol_malo', 'HASH_DE_PRUEBA', 'SUPERUSUARIO');

-- K-25: Cajero sin estacion
-- Objetivo: CK_USUARIO_ASIGNACION: el rol CAJERO exige estacion.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_USUARIO_ASIGNACION) violated.
INSERT INTO USUARIO_SISTEMA (ID_USUARIO, CI, NOMBRE_USUARIO, CLAVE_HASH, ROL)
VALUES (9425, 'T-1003', 'cajero_sin_estacion', 'HASH_DE_PRUEBA', 'CAJERO');

-- K-26: Usuario con estado no permitido
-- Objetivo: CHECK (ESTADO IN ('ACTIVO','BLOQUEADO','INACTIVO')).
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_USUARIO_ESTADO) violated.
INSERT INTO USUARIO_SISTEMA (ID_USUARIO, CI, NOMBRE_USUARIO, CLAVE_HASH, ROL, ESTADO)
VALUES (9426, 'T-1003', 'usuario_estado_malo', 'HASH_DE_PRUEBA', 'SUPERVISOR_ANH', 'SUSPENDIDO');

-- K-27: Surtidor con capacidad cero
-- Objetivo: CHECK (CAPACIDAD_MAXIMA IS NULL OR CAPACIDAD_MAXIMA > 0).
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_SURTIDOR_CAPACIDAD) violated.
INSERT INTO SURTIDOR (ID_SURTIDOR, ID_ESTACION, CAPACIDAD_MAXIMA) VALUES (9427, 9001, 0);


-- K-28: Responsable de despacho sin planta
-- Objetivo: CK_USUARIO_ASIGNACION: el rol RESP_DESPACHO exige planta.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_USUARIO_ASIGNACION) violated.
INSERT INTO USUARIO_SISTEMA (ID_USUARIO, CI, NOMBRE_USUARIO, CLAVE_HASH, ROL)
VALUES (9428, 'T-1003', 'despacho_sin_planta', 'HASH_DE_PRUEBA', 'RESP_DESPACHO');

-- K-29: Responsable de despacho con estacion y planta
-- Objetivo: CK_USUARIO_ASIGNACION: RESP_DESPACHO no puede tener estacion asignada.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_USUARIO_ASIGNACION) violated.
INSERT INTO USUARIO_SISTEMA (ID_USUARIO, CI, NOMBRE_USUARIO, CLAVE_HASH, ROL, ID_ESTACION, ID_PLANTA)
VALUES (9429, 'T-1003', 'despacho_con_estacion', 'HASH_DE_PRUEBA', 'RESP_DESPACHO', 9001, 9001);

-- K-30: Supervisor con planta asignada
-- Objetivo: CK_USUARIO_ASIGNACION: SUPERVISOR_ANH (cobertura nacional) no lleva estacion ni planta.
-- Esperado: ORA-02290: check constraint (ESQUEMA.CK_USUARIO_ASIGNACION) violated.
INSERT INTO USUARIO_SISTEMA (ID_USUARIO, CI, NOMBRE_USUARIO, CLAVE_HASH, ROL, ID_PLANTA)
VALUES (9430, 'T-1003', 'supervisor_con_planta', 'HASH_DE_PRUEBA', 'SUPERVISOR_ANH', 9001);


-- ============ ELIMINACION DE REGISTROS PADRE ============

-- E-01: Eliminar una persona con registros hijos
-- Objetivo: No se puede borrar una PERSONA referenciada (no se definio ON DELETE CASCADE).
-- Esperado: ORA-02292: integrity constraint (ESQUEMA.FK_...) violated - child record found. (La FK que Oracle nombra puede ser de cualquiera de las tablas hijas.)
DELETE FROM PERSONA WHERE CI = 'T-1001';

-- E-02: Eliminar un combustible referenciado
-- Objetivo: No se puede borrar un COMBUSTIBLE en uso.
-- Esperado: ORA-02292: integrity constraint (ESQUEMA.FK_...) violated - child record found.
DELETE FROM COMBUSTIBLE WHERE ID_COMBUSTIBLE = 9001;

-- E-03: Eliminar un dispensador con ventas
-- Objetivo: No se puede borrar un DISPENSADOR con ventas registradas.
-- Esperado: ORA-02292: integrity constraint (ESQUEMA.FK_VENTA_DISPENSADOR) violated - child record found.
DELETE FROM DISPENSADOR WHERE ID_DISPENSADOR = 9001;


-- ------------------------------------------------------------
-- LIMPIEZA: deshace todos los datos de prueba (setup incluido)
-- ------------------------------------------------------------
ROLLBACK;

-- Verificacion de limpieza (debe devolver 0):
SELECT COUNT(*) FROM PERSONA WHERE CI LIKE 'T-%';
