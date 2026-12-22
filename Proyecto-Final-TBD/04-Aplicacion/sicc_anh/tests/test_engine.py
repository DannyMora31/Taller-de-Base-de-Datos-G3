"""Valida el motor del Modo Demo contra los resultados calculados a mano en 05_Pruebas_Procedimientos.sql.

Se carga el MISMO conjunto mínimo de 03_Datos_Minimos.sql (reglas, precios, dispensadores 1..8) y se repiten los
escenarios V-01..V-10, B-01..B-03 y D-xx (despachos). Si el motor y el paquete PL/SQL coinciden, los valores esperados
son idénticos a los del script de Oracle.
"""

from __future__ import annotations

import sys
from datetime import date, datetime, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from core.demo_engine import ApiError, DemoEngine  # noqa: E402

F = datetime(2026, 12, 9, 10, 0, 0)


def fixture_03() -> DemoEngine:
    e = DemoEngine()
    db = e.db
    for i, (t, g, f) in enumerate([("GASOLINA NORMAL", "LIQUIDO", "GASOLINA"), ("GASOLINA ESPECIAL", "LIQUIDO", "GASOLINA"),
                                   ("GASOLINA PREMIUM", "LIQUIDO", "GASOLINA"), ("DIESEL", "LIQUIDO", "DIESEL"), ("GNV", "GAS", "GNV")], 1):
        db["COMBUSTIBLE"].append({"ID_COMBUSTIBLE": i, "TIPO": t, "ESTADO": "ACTIVO", "GRUPO": g, "FAMILIA": f})
    for i, n in enumerate(["AUTOMOVIL", "MOTOCICLETA", "CAMION"], 1):
        db["TIPO_VEHICULO"].append({"ID_TIPO_VEHICULO": i, "NOMBRE": n, "DESCRIPCION": n})
    db["TIPO_SERVICIO"] += [{"ID_TIPO_SERVICIO": 1, "NOMBRE": "PARTICULAR", "TIPO": "PRIVADO"}, {"ID_TIPO_SERVICIO": 2, "NOMBRE": "TRANSPORTE PUBLICO", "TIPO": "PUBLICO"}]
    ini = date(2026, 12, 1)
    db["REGLA_PRECIO"] += [
        {"ID_REGLA_PRECIO": 1, "ID_REGLA": 1, "ID_COMBUSTIBLE": 1, "PRECIO_SUBVENCIONADO": 3.74, "FECHA_INICIO": ini, "FECHA_FIN": None},
        {"ID_REGLA_PRECIO": 2, "ID_REGLA": 2, "ID_COMBUSTIBLE": 4, "PRECIO_SUBVENCIONADO": 3.72, "FECHA_INICIO": ini, "FECHA_FIN": None},
    ]
    for i, (tv, ts, c) in enumerate([(1, 1, 40), (2, 1, 15), (1, 2, 100), (3, 2, 200)], 1):
        db["REGLA_CUPO"].append({"ID_REGLA_CUPO": i, "ID_REGLA": i + 2, "ID_TIPO_VEHICULO": tv, "PERIODO_DIAS": 7, "CANTIDAD_MAXIMA": c,
                                 "FECHA_INICIO": ini, "FECHA_FIN": None, "ID_TIPO_SERVICIO": ts, "GRUPO": "LIQUIDO"})
    db["REGLA_BIDON"].append({"ID_REGLA_BIDON": 1, "ID_REGLA": 7, "PERIODO_DIAS": 7, "ESTADO_SUBVENCION": "ACTIVA", "FECHA_INICIO": ini,
                              "FECHA_FIN": None, "CANTIDAD_TOPE": 60, "CANTIDAD_SUBVENCIONADA": 20})
    for i, (idc, f, usd, bs) in enumerate([(1, date(2026, 12, 1), 1.25, 8.7), (2, ini, 1.5, 10.44), (3, ini, 1.75, 12.18), (4, ini, 1.4, 9.744),
                                           (5, ini, 0.4, 2.784), (1, date(2026, 12, 8), 1.3, 9.048)], 1):
        db["PRECIO_DIARIO_REFERENCIA"].append({"ID_PRECIO_DIARIO": i, "ID_COMBUSTIBLE": idc, "FECHA": f, "TIPO_CAMBIO_DOLAR": 6.96,
                                               "PRECIO_INTERNACIONAL_USD": usd, "PRECIO_INTERNACIONAL_BS": bs})
    db["ESTACION_SERVICIO"] += [{"ID_ESTACION": 1, "NOMBRE": "E1", "DIRECCION": "x", "CIUDAD": "C", "DEPARTAMENTO": "D", "LATITUD": None, "LONGITUD": None, "ESTADO": "ACTIVO"}]
    for i, (est, cap) in enumerate([(1, 40000), (1, 40000), (1, None)], 1):
        db["SURTIDOR"].append({"ID_SURTIDOR": i, "ID_ESTACION": est, "ESTADO": "ACTIVO", "CAPACIDAD_MAXIMA": cap})
    for i, (s, c) in enumerate([(1, 1), (1, 4), (2, 1), (2, 3), (2, 2), (3, 5)], 1):
        db["DISPENSADOR"].append({"ID_DISPENSADOR": i, "ID_SURTIDOR": s, "ID_COMBUSTIBLE": c, "NUMERO_MANGUERA": f"M{i}", "ESTADO": "ACTIVO"})
    db["PLANTA_ALMACENAMIENTO"].append({"ID_PLANTA": 1, "NOMBRE": "P", "UBICACION": "u", "CAPACIDAD_MAXIMA": 5000000})
    db["EMPRESA_TRANSPORTE"].append({"ID_EMPRESA": 1, "NOMBRE": "E", "NIT": "1", "TELEFONO": None, "DIRECCION": None, "ESTADO": "ACTIVO"})
    db["PERSONA"].append({"CI": "U1", "NOMBRE": "CAJ", "APELLIDO": "A", "TELEFONO": None, "CORREO": None, "ESTADO": "ACTIVO", "DIRECCION": None, "HUELLA_DIGITAL": None})
    db["PERSONA"].append({"CI": "U2", "NOMBRE": "RES", "APELLIDO": "B", "TELEFONO": None, "CORREO": None, "ESTADO": "ACTIVO", "DIRECCION": None, "HUELLA_DIGITAL": None})
    db["CONDUCTOR"].append({"ID_CONDUCTOR": 1, "LICENCIA": "L", "ESTADO": "ACTIVO", "CI": "U2"})
    for p in ("CIS-001", "CIS-002"):
        db["CISTERNA"].append({"PLACA_CISTERNA": p, "ID_EMPRESA": 1, "ID_CONDUCTOR": 1, "CAPACIDAD_COMBUSTIBLE": 30000, "ESTADO": "ACTIVO", "UNIDAD_MEDIDA": "LITRO"})
    for i, (est, rol, ide, idp) in enumerate([("c", "CAJERO", 1, None), ("r", "RESP_DESPACHO", None, 1)], 1):
        db["USUARIO_SISTEMA"].append({"ID_USUARIO": i, "CI": f"U{i}", "NOMBRE_USUARIO": est, "CLAVE_HASH": "x", "ROL": rol, "ESTADO": "ACTIVO", "INTENTOS_FALLIDOS": 0,
                                      "FECHA_ULTIMO_ACCESO": None, "ID_ESTACION": ide, "ID_PLANTA": idp, "FECHA_CREACION": ini, "FECHA_CAMBIO_CLAVE": ini})
    db["EXISTENCIA_SURTIDOR"] += [
        {"ID_EXISTENCIA": 1, "ID_SURTIDOR": 1, "ID_COMBUSTIBLE": 1, "CANTIDAD_DISPONIBLE": 25000, "FECHA_ACTUALIZACION": datetime(2026, 12, 1, 6)},
        {"ID_EXISTENCIA": 2, "ID_SURTIDOR": 1, "ID_COMBUSTIBLE": 4, "CANTIDAD_DISPONIBLE": 10000, "FECHA_ACTUALIZACION": datetime(2026, 12, 1, 6)},
    ]
    return e


class Caso:
    def __init__(self) -> None:
        self.e = fixture_03()
        self.ok = 0
        self.fallas: list[str] = []

    def duenio(self, ci: str, placa: str, tv: int, ts: int, comb: int, tanque: float, ci_ruat: str | None = None) -> None:
        self.persona(ci)
        self.e.db["VEHICULO"].append({"PLACA_VEHICULO": placa, "CI": ci, "ID_TIPO_VEHICULO": tv, "ESTADO": "ACTIVO"})
        self.e.db["RUAT"].append({"ID_RUAT": len(self.e.db["RUAT"]) + 1, "PLACA_VEHICULO": placa, "MARCA": "P", "MODELO": "P", "ANIO": 2020, "COLOR": None,
                                  "CAPACIDAD_TANQUE": tanque, "FECHA_REGISTRO": date(2026, 1, 1), "ESTADO_REGISTRO": "ACTIVO", "ID_TIPO_SERVICIO": ts,
                                  "CI_PROPIETARIO": ci_ruat or ci, "ID_COMBUSTIBLE": comb, "CILINDRADA": None})

    def persona(self, ci: str) -> None:
        if not self.e.get("PERSONA", CI=ci):
            self.e.db["PERSONA"].append({"CI": ci, "NOMBRE": "PRUEBA", "APELLIDO": ci, "TELEFONO": None, "CORREO": None, "ESTADO": "ACTIVO", "DIRECCION": None, "HUELLA_DIGITAL": None})

    def vta(self, disp: int, ci: str, placa: str | None, cant: float, huella: int, ts: datetime) -> dict:
        return self.e._procesar_venta(1, disp, ci, placa, cant, huella, ts, True)

    def v(self, id_venta: int | None) -> dict | None:
        return self.e.get("VENTA", ID_VENTA=id_venta) if id_venta else None

    def chk(self, idt: str, desc: str, esperado, obtenido) -> None:
        if (esperado is None and obtenido is None) or (esperado is not None and obtenido is not None and (
                abs(esperado - obtenido) < 1e-6 if isinstance(esperado, (int, float)) and isinstance(obtenido, (int, float)) else esperado == obtenido)):
            self.ok += 1
        else:
            self.fallas.append(f"{idt} {desc}: esperado={esperado} obtenido={obtenido}")

    def chkv(self, idt: str, id_venta: int | None, tipo: str, cant: float, monto: float) -> None:
        v = self.v(id_venta)
        self.chk(idt, "tipo_precio", tipo, v["TIPO_PRECIO"] if v else None)
        self.chk(idt, "cantidad", cant, v["CANTIDAD"] if v else None)
        self.chk(idt, "monto_total", monto, v["MONTO_TOTAL"] if v else None)

    def n_alerta(self, tipo: str, **eq) -> int:
        return len([a for a in self.e.db["ALERTA"] if a["TIPO_ALERTA"] == tipo and all(a[k] == v for k, v in eq.items())])


def correr_escenarios() -> Caso:
    c = Caso()
    # V-01
    c.duenio("X01", "XT-01", 1, 1, 1, 50)
    r = c.vta(1, "X01", "XT-01", 30, 1, F)
    c.chk("V-01", "estado", "OK", r["estado"]); c.chk("V-01", "sin 2da", None, r["id_venta_2"])
    c.chkv("V-01", r["id_venta_1"], "SUBVENCIONADO", 30, 112.20)
    v = c.v(r["id_venta_1"])
    c.chk("V-01", "regla cupo", 1, v["ID_REGLA_CUPO"]); c.chk("V-01", "regla precio", 1, v["ID_REGLA_PRECIO"]); c.chk("V-01", "huella", 1, v["HUELLA_VERIFICADA"])
    # V-02
    c.duenio("X02", "XT-02", 1, 1, 1, 50)
    c.vta(1, "X02", "XT-02", 30, 1, F)
    r = c.vta(1, "X02", "XT-02", 20, 1, F + timedelta(hours=1))
    c.chkv("V-02a", r["id_venta_1"], "SUBVENCIONADO", 10, 37.40); c.chkv("V-02b", r["id_venta_2"], "INTERNACIONAL", 10, 90.48)
    c.chk("V-02b", "precio diario id 6", 6, c.v(r["id_venta_2"])["ID_PRECIO_DIARIO"]); c.chk("V-02b", "regla precio NULL", None, c.v(r["id_venta_2"])["ID_REGLA_PRECIO"])
    r = c.vta(1, "X02", "XT-02", 5, 1, F + timedelta(hours=2))
    c.chkv("V-02c", r["id_venta_1"], "INTERNACIONAL", 5, 45.24); c.chk("V-02c", "sin 2da", None, r["id_venta_2"])
    r = c.vta(1, "X02", "XT-02", 40, 1, datetime(2026, 12, 15, 10))
    c.chkv("V-02d", r["id_venta_1"], "SUBVENCIONADO", 40, 149.60); c.chk("V-02d", "sin 2da", None, r["id_venta_2"])
    # V-03
    c.duenio("X03", "XT-03", 1, 1, 1, 50)
    r = c.vta(1, "X03", "XT-03", 20, 0, F)
    c.chkv("V-03", r["id_venta_1"], "INTERNACIONAL", 20, 180.96); c.chk("V-03", "huella 0", 0, c.v(r["id_venta_1"])["HUELLA_VERIFICADA"])
    c.chk("V-03", "regla cupo 1", 1, c.v(r["id_venta_1"])["ID_REGLA_CUPO"]); c.chk("V-03", "alerta SIN_HUELLA", 1, c.n_alerta("SIN_HUELLA", ID_VENTA=r["id_venta_1"]))
    # V-04
    c.duenio("X04", "XT-04", 1, 1, 1, 50); c.persona("X05"); c.duenio("X06", "XT-06", 1, 1, 1, 50)
    r = c.vta(1, "X05", "XT-04", 20, 1, F)
    c.chkv("V-04a", r["id_venta_1"], "INTERNACIONAL", 20, 180.96); c.chk("V-04a", "sin cupo", None, c.v(r["id_venta_1"])["ID_REGLA_CUPO"])
    c.chk("V-04a", "alerta comprador", 1, c.n_alerta("COMPRADOR_NO_PROPIETARIO", ID_VENTA=r["id_venta_1"]))
    r = c.vta(1, "X06", "XT-04", 10, 1, F)
    c.chkv("V-04b", r["id_venta_1"], "SUBVENCIONADO", 10, 37.40); c.chk("V-04b", "usa cupo 1", 1, c.v(r["id_venta_1"])["ID_REGLA_CUPO"])
    # V-05
    c.persona("X08"); c.duenio("X07", "XT-05", 1, 1, 1, 40, "X08")
    r = c.vta(1, "X07", "XT-05", 10, 1, F)
    c.chkv("V-05", r["id_venta_1"], "INTERNACIONAL", 10, 90.48); c.chk("V-05", "sin cupo", None, c.v(r["id_venta_1"])["ID_REGLA_CUPO"])
    c.chk("V-05", "alerta en placa", 1, c.n_alerta("PROPIETARIO_NO_COINCIDE", PLACA_VEHICULO="XT-05"))
    # V-06
    c.duenio("X09", "XT-09", 1, 1, 1, 50)
    r = c.vta(4, "X09", "XT-09", 10, 1, F)
    c.chkv("V-06", r["id_venta_1"], "INTERNACIONAL", 10, 121.80); c.chk("V-06", "precio diario 3", 3, c.v(r["id_venta_1"])["ID_PRECIO_DIARIO"])
    # V-07
    c.duenio("X10", "XT-10", 1, 1, 1, 50)
    c.vta(1, "X10", "XT-10", 5, 1, F); c.chk("V-07a", "sin alerta", 0, c.n_alerta("COMPRAS_SIMULTANEAS", CI="X10"))
    c.vta(3, "X10", "XT-10", 5, 1, F + timedelta(minutes=3)); c.chk("V-07b", "alerta 1", 1, c.n_alerta("COMPRAS_SIMULTANEAS", CI="X10"))
    c.vta(3, "X10", "XT-10", 5, 1, F + timedelta(minutes=20)); c.chk("V-07c", "sigue 1", 1, c.n_alerta("COMPRAS_SIMULTANEAS", CI="X10"))
    # V-08
    c.duenio("X11", "XT-11", 1, 1, 1, 50)
    # Regla nueva del contrato: una carga mayor que el tanque (60 > 50) se RECHAZA; no se guarda venta, sí la alerta.
    n_ventas = len(c.e.db["VENTA"])
    q = c.e._procesar_venta(1, 1, "X11", "XT-11", 60, 1, F, False)        # cotización: ya avisa, sin guardar nada
    c.chk("V-08", "cotiza rechazada", "RECHAZADA", q["estado"]); c.chk("V-08", "cotiza sin alerta guardada", 0, c.n_alerta("CARGA_EXCEDE_TANQUE", PLACA_VEHICULO="XT-11"))
    r = c.vta(1, "X11", "XT-11", 60, 1, F)
    c.chk("V-08", "estado", "RECHAZADA", r["estado"]); c.chk("V-08", "sin venta", None, r["id_venta_1"])
    c.chk("V-08", "no se guardó venta", n_ventas, len(c.e.db["VENTA"]))
    c.chk("V-08", "mensaje", True, "CARGA_EXCEDE_TANQUE" in r["mensaje"] and "(60 L)" in r["mensaje"] and "(50 L)" in r["mensaje"])
    c.chk("V-08", "alerta carga", 1, c.n_alerta("CARGA_EXCEDE_TANQUE", PLACA_VEHICULO="XT-11"))
    # Hasta el tanque (50 = 50) sí se vende: 40 subvencionado + 10 internacional
    r = c.vta(1, "X11", "XT-11", 50, 1, F + timedelta(hours=1))
    c.chkv("V-08a", r["id_venta_1"], "SUBVENCIONADO", 40, 149.60); c.chkv("V-08b", r["id_venta_2"], "INTERNACIONAL", 10, 90.48)
    c.chk("V-08", "sin alerta nueva", 1, c.n_alerta("CARGA_EXCEDE_TANQUE", PLACA_VEHICULO="XT-11"))
    # V-09
    c.duenio("X12", "XT-12", 3, 2, 4, 300)
    r = c.vta(2, "X12", "XT-12", 150, 1, F)
    c.chkv("V-09a", r["id_venta_1"], "SUBVENCIONADO", 150, 558.00); c.chk("V-09a", "regla cupo 4", 4, c.v(r["id_venta_1"])["ID_REGLA_CUPO"])
    r = c.vta(2, "X12", "XT-12", 100, 1, F + timedelta(hours=1))
    c.chkv("V-09b", r["id_venta_1"], "SUBVENCIONADO", 50, 186.00); c.chkv("V-09c", r["id_venta_2"], "INTERNACIONAL", 50, 487.20)
    # V-10
    c.duenio("X13", "XT-13", 1, 2, 5, 60)
    r = c.vta(6, "X13", "XT-13", 40, 1, F)
    c.chkv("V-10", r["id_venta_1"], "INTERNACIONAL", 40, 111.36); c.chk("V-10", "sin cupo", None, c.v(r["id_venta_1"])["ID_REGLA_CUPO"])
    # B-01
    c.duenio("X14", "XT-14", 1, 1, 1, 50)
    r = c.vta(1, "X14", None, 15, 1, F)
    c.chk("B-01a", "estado", "OK", r["estado"]); c.chkv("B-01a", r["id_venta_1"], "SUBVENCIONADO", 15, 56.10)
    c.chk("B-01a", "placa NULL", None, c.v(r["id_venta_1"])["PLACA_VEHICULO"]); c.chk("B-01a", "regla bidon", 1, c.v(r["id_venta_1"])["ID_REGLA_BIDON"])
    r = c.vta(1, "X14", None, 30, 1, F + timedelta(hours=1))
    c.chkv("B-01b", r["id_venta_1"], "SUBVENCIONADO", 5, 18.70); c.chkv("B-01b2", r["id_venta_2"], "INTERNACIONAL", 25, 226.20)
    r = c.vta(1, "X14", None, 30, 1, F + timedelta(hours=2))
    c.chk("B-01c", "PARCIAL", "PARCIAL", r["estado"]); c.chkv("B-01c", r["id_venta_1"], "INTERNACIONAL", 15, 135.72)
    c.chk("B-01c", "alerta tope 1", 1, c.n_alerta("BIDON_TOPE_EXCEDIDO", CI="X14"))
    r = c.vta(1, "X14", None, 10, 1, F + timedelta(hours=3))
    c.chk("B-01d", "RECHAZADA", "RECHAZADA", r["estado"]); c.chk("B-01d", "sin venta", None, r["id_venta_1"]); c.chk("B-01d", "alerta tope 2", 2, c.n_alerta("BIDON_TOPE_EXCEDIDO", CI="X14"))
    c.chk("B-01", "total bidon 60", 60, sum(x["CANTIDAD"] for x in c.e.db["VENTA"] if x["CI_COMPRADOR"] == "X14"))
    # B-02 / B-03
    c.persona("X15")
    r = c.vta(1, "X15", None, 10, 1, F)
    c.chkv("B-02", r["id_venta_1"], "INTERNACIONAL", 10, 90.48); c.chk("B-02", "sin cupo", None, c.v(r["id_venta_1"])["ID_REGLA_CUPO"])
    c.persona("X16")
    r = c.vta(6, "X16", None, 10, 1, F)
    c.chk("B-03", "RECHAZADA", "RECHAZADA", r["estado"]); c.chk("B-03", "alerta no permitido", 1, c.n_alerta("BIDON_NO_PERMITIDO", CI="X16"))
    # Despachos
    r = c.e._procesar_despacho(2, 1, "CIS-001", 1, 1, 10000, F)           # estimada ~25000-ventas ... + 10000 <= 40000
    c.chk("D-01", "estado", "OK", r["estado"])
    r = c.e._procesar_despacho(2, 1, "CIS-001", 1, 1, 20000, F + timedelta(minutes=1))   # supera capacidad
    c.chk("D-02", "RECHAZADA", "RECHAZADA", r["estado"])
    c.chk("D-02", "auditoria rechazo", 1, len([a for a in c.e.db["AUDITORIA_GENERAL"] if a["ACCION"] == "RECHAZO_CAPACIDAD_SURTIDOR"]))
    r = c.e._procesar_despacho(2, 1, None, 3, 5, 5000, F)                    # GNV por ducto sin cisterna
    c.chk("D-03", "GNV por ducto OK", "OK", r["estado"])
    try:
        c.e._procesar_despacho(2, 1, None, 1, 1, 100, F)
        c.chk("D-04", "liquido sin cisterna", "ApiError", "sin error")
    except ApiError as exc:
        c.chk("D-04", "codigo", 20023, exc.codigo)
    return c


def test_motor_replica_pruebas_05() -> None:
    c = correr_escenarios()
    assert not c.fallas, "Fallas:\n" + "\n".join(c.fallas)
    assert c.ok > 100


def test_permisos_api() -> None:
    e = fixture_03()
    # el cajero (id 1) no puede leer personas ni auditoría
    for ds in ("PERSONAS", "AUDITORIA", "USUARIOS"):
        try:
            e.listar(1, ds)
            raise AssertionError(f"el cajero no debería leer {ds}")
        except ApiError as exc:
            assert exc.codigo == 20101
    # el cajero no puede registrar despachos; el responsable no puede registrar ventas
    try:
        e.registrar_despacho(1, 1, "CIS-001", 1, 1, 100)
        raise AssertionError("cajero no debe despachar")
    except ApiError as exc:
        assert exc.codigo == 20101
    try:
        e.registrar_venta(2, 1, "U1", None, 5, 1)
        raise AssertionError("resp. despacho no debe vender")
    except ApiError as exc:
        assert exc.codigo == 20101


def _con_usuarios_extra() -> DemoEngine:
    """fixture_03 + una segunda estación y usuarios 3 (ADMIN_ESTACION, est. 1), 4 (ADMIN_SISTEMA), 5 (SUPERVISOR_ANH)."""
    e = fixture_03()
    e.db["ESTACION_SERVICIO"].append({"ID_ESTACION": 2, "NOMBRE": "E2", "DIRECCION": "y", "CIUDAD": "C", "DEPARTAMENTO": "D", "LATITUD": None, "LONGITUD": None, "ESTADO": "ACTIVO"})
    e.db["SURTIDOR"].append({"ID_SURTIDOR": 4, "ID_ESTACION": 2, "ESTADO": "ACTIVO", "CAPACIDAD_MAXIMA": 30000})
    for i, (rol, ide) in enumerate([("ADMIN_ESTACION", 1), ("ADMIN_SISTEMA", None), ("SUPERVISOR_ANH", None)], 3):
        e.db["PERSONA"].append({"CI": f"U{i}", "NOMBRE": rol, "APELLIDO": "T", "TELEFONO": None, "CORREO": None, "ESTADO": "ACTIVO", "DIRECCION": None, "HUELLA_DIGITAL": None})
        e.db["USUARIO_SISTEMA"].append({"ID_USUARIO": i, "CI": f"U{i}", "NOMBRE_USUARIO": rol.lower(), "CLAVE_HASH": "x", "ROL": rol, "ESTADO": "ACTIVO",
                                        "INTENTOS_FALLIDOS": 0, "FECHA_ULTIMO_ACCESO": None, "ID_ESTACION": ide, "ID_PLANTA": None,
                                        "FECHA_CREACION": date(2026, 1, 1), "FECHA_CAMBIO_CLAVE": date(2026, 1, 1)})
    return e


def test_crud_surtidores_dispensadores() -> None:
    e = _con_usuarios_extra()
    ADM_EST, ADM_SIS = 3, 4
    # crear y editar en su estación
    ok, msg = e.guardar(ADM_EST, "SURTIDOR", "CREAR", {"ID_ESTACION": 1, "FAMILIA": "GASOLINA", "CAPACIDAD_MAXIMA": 20000})
    assert ok, msg
    nuevo_s = max(s["ID_SURTIDOR"] for s in e.db["SURTIDOR"])
    ok, msg = e.guardar(ADM_EST, "SURTIDOR", "EDITAR", {"CAPACIDAD_MAXIMA": 25000.0}, nuevo_s)
    assert ok and e.get("SURTIDOR", ID_SURTIDOR=nuevo_s)["CAPACIDAD_MAXIMA"] == 25000.0, msg
    # alcance: no puede tocar la estación 2; EDITAR no mueve el surtidor de estación (solo CAPACIDAD_MAXIMA)
    assert not e.guardar(ADM_EST, "SURTIDOR", "EDITAR", {"CAPACIDAD_MAXIMA": 1000.0}, 4)[0]
    assert not e.guardar(ADM_EST, "SURTIDOR", "EDITAR", {"ID_ESTACION": 2}, nuevo_s)[0]
    assert e.get("SURTIDOR", ID_SURTIDOR=nuevo_s)["ID_ESTACION"] == 1
    assert not e.guardar(ADM_EST, "SURTIDOR", "ELIMINAR", {}, 4)[0]
    # dispensador: crear, manguera duplicada, editar, mover a surtidor ajeno
    ok, msg = e.guardar(ADM_EST, "DISPENSADOR", "CREAR", {"ID_SURTIDOR": nuevo_s, "ID_COMBUSTIBLE": 1, "NUMERO_MANGUERA": "M1"})
    assert ok, msg
    nuevo_d = max(d["ID_DISPENSADOR"] for d in e.db["DISPENSADOR"])
    assert not e.guardar(ADM_EST, "DISPENSADOR", "CREAR", {"ID_SURTIDOR": nuevo_s, "ID_COMBUSTIBLE": 2, "NUMERO_MANGUERA": "M1"})[0]
    ok, msg = e.guardar(ADM_EST, "DISPENSADOR", "EDITAR", {"ID_COMBUSTIBLE": 2, "NUMERO_MANGUERA": "M9"}, nuevo_d)
    fila_d = e.get("DISPENSADOR", ID_DISPENSADOR=nuevo_d)
    assert ok and fila_d["NUMERO_MANGUERA"] == "M9" and fila_d["ID_COMBUSTIBLE"] == 2, msg
    ok, msg = e.guardar(ADM_EST, "DISPENSADOR", "EDITAR", {"ID_COMBUSTIBLE": 2, "NUMERO_MANGUERA": "M9"}, nuevo_d)
    assert ok, f"guardar sin cambios no debe chocar consigo mismo: {msg}"
    # EDITAR no cambia el surtidor (fuera del contrato): sin campos permitidos se rechaza
    assert not e.guardar(ADM_EST, "DISPENSADOR", "EDITAR", {"ID_SURTIDOR": 4}, nuevo_d)[0]
    assert e.get("DISPENSADOR", ID_DISPENSADOR=nuevo_d)["ID_SURTIDOR"] == nuevo_s
    # eliminar: el surtidor con dispensador no se borra; primero el dispensador, luego el surtidor
    ok, msg = e.guardar(ADM_EST, "SURTIDOR", "ELIMINAR", {}, nuevo_s)
    assert not ok and "dispensador" in msg, msg
    assert e.guardar(ADM_EST, "DISPENSADOR", "ELIMINAR", {}, nuevo_d)[0]
    assert e.guardar(ADM_EST, "SURTIDOR", "ELIMINAR", {}, nuevo_s)[0]
    assert e.get("SURTIDOR", ID_SURTIDOR=nuevo_s) is None
    assert any(a["ACCION"] == "DELETE" and a["MODULO"] == "SURTIDOR" for a in e.db["AUDITORIA_GENERAL"])
    # los ids eliminados no se reutilizan (como una secuencia de Oracle)
    assert e.guardar(ADM_SIS, "SURTIDOR", "CREAR", {"ID_ESTACION": 2, "FAMILIA": "DIESEL", "CAPACIDAD_MAXIMA": 1000})[0]
    assert max(s["ID_SURTIDOR"] for s in e.db["SURTIDOR"]) > nuevo_s
    # dispensador con ventas: no se borra ni cambia de combustible
    e._procesar_venta(1, 1, "U1", None, 5, 1, F, True)
    assert e.where("VENTA", ID_DISPENSADOR=1)
    ok, msg = e.guardar(ADM_SIS, "DISPENSADOR", "ELIMINAR", {}, 1)
    assert not ok and "venta" in msg and "Inactivar" in msg, msg
    assert not e.guardar(ADM_SIS, "DISPENSADOR", "EDITAR", {"ID_COMBUSTIBLE": 2}, 1)[0]
    assert e.guardar(ADM_SIS, "DISPENSADOR", "EDITAR", {"NUMERO_MANGUERA": "M1-B"}, 1)[0]
    # entidades sin ELIMINAR y roles sin permiso
    assert not e.guardar(ADM_SIS, "ESTACION", "ELIMINAR", {}, 1)[0]
    assert not e.guardar(1, "SURTIDOR", "ELIMINAR", {}, 3)[0]   # cajero


def test_alertas_solo_supervisor() -> None:
    e = _con_usuarios_extra()
    e._procesar_venta(1, 1, "U1", None, 5, 0, F, True)          # bidón sin huella -> genera alerta(s)
    ids = [a["ID_ALERTA"] for a in e.db["ALERTA"]]
    assert ids, "se esperaba al menos una alerta"
    for uid in (1, 3, 4):                                    # cajero, admin. de estación, admin. del sistema
        ok, msg = e.guardar(uid, "ALERTA", "CAMBIAR_ESTADO", {"ESTADO": "REVISADA"}, ids[0])
        assert not ok, f"usuario {uid} no debería cambiar alertas"
    for i in ids:
        ok, msg = e.guardar(5, "ALERTA", "CAMBIAR_ESTADO", {"ESTADO": "REVISADA"}, i)
        assert ok, msg
    assert all(a["ESTADO"] == "REVISADA" for a in e.db["ALERTA"])
    assert not e.guardar(5, "ALERTA", "CAMBIAR_ESTADO", {"ESTADO": "INVENTADO"}, ids[0])[0]


def test_alertas_cambio_en_lote() -> None:
    e = _con_usuarios_extra()
    for i in range(3):                                          # bidón sin huella -> una alerta cada una
        e._procesar_venta(1, 1, "U1", None, 2, 0, F + timedelta(hours=i), True)
    ids = [a["ID_ALERTA"] for a in e.db["ALERTA"]]
    assert len(ids) >= 3
    lista = ",".join(str(i) for i in ids)
    for uid in (1, 3, 4):                                       # solo el supervisor
        assert not e.guardar(uid, "ALERTA", "CAMBIAR_ESTADO_LOTE", {"ESTADO": "REVISADA"}, lista)[0]
    # todo o nada: un id inexistente impide el cambio de todas
    ok, msg = e.guardar(5, "ALERTA", "CAMBIAR_ESTADO_LOTE", {"ESTADO": "REVISADA"}, lista + ",99999")
    assert not ok and "99999" in msg, msg
    assert all(a["ESTADO"] == "PENDIENTE" for a in e.db["ALERTA"])
    assert not e.guardar(5, "ALERTA", "CAMBIAR_ESTADO_LOTE", {"ESTADO": "INVENTADO"}, lista)[0]
    ok, msg = e.guardar(5, "ALERTA", "CAMBIAR_ESTADO_LOTE", {"ESTADO": "REVISADA"}, lista)
    assert ok and f"{len(ids)} alerta(s) pasaron a REVISADA" in msg, msg
    assert all(a["ESTADO"] == "REVISADA" for a in e.db["ALERTA"])


def test_subvencion_bidon() -> None:
    e = _con_usuarios_extra()
    rb = e.db["REGLA_BIDON"][0]
    idr, ant = rb["ID_REGLA_BIDON"], rb["ESTADO_SUBVENCION"]
    otro = "INACTIVA" if ant == "ACTIVA" else "ACTIVA"
    for uid in (1, 3, 5):                                       # solo ADMIN_SISTEMA
        assert not e.guardar(uid, "REGLA_BIDON", "CAMBIAR_SUBVENCION", {"ESTADO_SUBVENCION": otro}, idr)[0]
    assert not e.guardar(4, "REGLA_BIDON", "CAMBIAR_SUBVENCION", {"ESTADO_SUBVENCION": "QUIZAS"}, idr)[0]
    ok, msg = e.guardar(4, "REGLA_BIDON", "CAMBIAR_SUBVENCION", {"ESTADO_SUBVENCION": otro}, str(idr))   # clave como texto (Oracle)
    assert ok and rb["ESTADO_SUBVENCION"] == otro, msg
    ok, msg = e.guardar(4, "REGLA_BIDON", "CAMBIAR_SUBVENCION", {"ESTADO_SUBVENCION": ant}, idr)
    assert ok and rb["ESTADO_SUBVENCION"] == ant, msg


def test_venta_bidon_sin_tipo_vehiculo_ni_servicio() -> None:
    c = Caso()
    c.e = _con_usuarios_extra()
    c.duenio("XB1", "XB-01", 1, 1, 1, 50)
    c.vta(1, "XB1", "XB-01", 10, 1, F)                       # con vehículo
    r = c.vta(1, "XB1", None, 10, 1, F + timedelta(hours=1))  # en bidón
    assert r["id_venta_1"], r
    df = c.e.listar(5, "VENTAS")
    bid = df[df["ES_BIDON"]]
    veh = df[~df["ES_BIDON"]]
    assert not bid.empty and not veh.empty
    assert bid["TIPO_VEHICULO"].isna().all() and bid["TIPO_SERVICIO"].isna().all(), bid[["TIPO_VEHICULO", "TIPO_SERVICIO"]]
    assert veh["TIPO_VEHICULO"].notna().all() and veh["TIPO_SERVICIO"].notna().all()
    todo = df[["TIPO_VEHICULO", "TIPO_SERVICIO"]].astype("string").fillna("").apply(lambda s: s.str.upper())
    assert not todo.isin(["BIDON", "BIDÓN"]).any().any()


if __name__ == "__main__":
    caso = correr_escenarios()
    print(f"OK: {caso.ok}  FALLAS: {len(caso.fallas)}")
    for f in caso.fallas:
        print("FALLA", f)
    test_permisos_api()
    print("Permisos: OK")
    test_crud_surtidores_dispensadores()
    print("CRUD surtidores/dispensadores: OK")
    test_alertas_solo_supervisor()
    print("Alertas solo supervisor: OK")
    test_venta_bidon_sin_tipo_vehiculo_ni_servicio()
    print("Venta en bidón sin TIPO_VEHICULO/TIPO_SERVICIO: OK")
    test_alertas_cambio_en_lote()
    print("Alertas CAMBIAR_ESTADO_LOTE: OK")
    test_subvencion_bidon()
    print("REGLA_BIDON CAMBIAR_SUBVENCION: OK")
    assert not caso.fallas, "hay escenarios con fallas"


def test_tipo_de_surtidor_por_familia() -> None:
    """El tipo de surtidor sale de la familia de sus combustibles; las mangueras deben ser de esa familia."""
    e = _con_usuarios_extra()
    ADM_EST, ADM_SIS = 3, 4
    # familia y capacidad son obligatorias, y la familia debe ser válida
    assert not e.guardar(ADM_EST, "SURTIDOR", "CREAR", {"ID_ESTACION": 1, "CAPACIDAD_MAXIMA": 5000})[0]
    assert not e.guardar(ADM_EST, "SURTIDOR", "CREAR", {"ID_ESTACION": 1, "FAMILIA": "AGUA", "CAPACIDAD_MAXIMA": 5000})[0]
    assert not e.guardar(ADM_EST, "SURTIDOR", "CREAR", {"ID_ESTACION": 1, "FAMILIA": "DIESEL"})[0]
    # gas: nace con 1 medición en 0, TIPO=GNV, UNIDAD=m3
    assert e.guardar(ADM_EST, "SURTIDOR", "CREAR", {"ID_ESTACION": 1, "FAMILIA": "GNV", "CAPACIDAD_MAXIMA": 5000})[0]
    gnv = max(s["ID_SURTIDOR"] for s in e.db["SURTIDOR"])
    assert len(e.where("EXISTENCIA_SURTIDOR", ID_SURTIDOR=gnv)) == 1
    fila = e.listar(ADM_SIS, "SURTIDORES").set_index("ID_SURTIDOR").loc[gnv]
    assert fila["TIPO"] == "GNV" and fila["UNIDAD"] == "m3"
    # gasolina: nace con las 3 gasolinas; diésel con 1
    assert e.guardar(ADM_EST, "SURTIDOR", "CREAR", {"ID_ESTACION": 1, "FAMILIA": "GASOLINA", "CAPACIDAD_MAXIMA": 20000})[0]
    gas = max(s["ID_SURTIDOR"] for s in e.db["SURTIDOR"])
    assert len(e.where("EXISTENCIA_SURTIDOR", ID_SURTIDOR=gas)) == 3
    assert e.guardar(ADM_EST, "SURTIDOR", "CREAR", {"ID_ESTACION": 1, "FAMILIA": "DIESEL", "CAPACIDAD_MAXIMA": 20000})[0]
    die = max(s["ID_SURTIDOR"] for s in e.db["SURTIDOR"])
    assert len(e.where("EXISTENCIA_SURTIDOR", ID_SURTIDOR=die)) == 1
    tipos = e.listar(ADM_SIS, "SURTIDORES").set_index("ID_SURTIDOR")["TIPO"]
    assert tipos[gas] == "GASOLINA" and tipos[die] == "DIESEL"
    # mangueras: solo combustibles de la familia (1,2,3 = gasolinas, 4 = diésel, 5 = GNV)
    assert not e.guardar(ADM_EST, "DISPENSADOR", "CREAR", {"ID_SURTIDOR": gas, "ID_COMBUSTIBLE": 4, "NUMERO_MANGUERA": "M1"})[0]
    assert not e.guardar(ADM_EST, "DISPENSADOR", "CREAR", {"ID_SURTIDOR": gas, "ID_COMBUSTIBLE": 5, "NUMERO_MANGUERA": "M1"})[0]
    assert e.guardar(ADM_EST, "DISPENSADOR", "CREAR", {"ID_SURTIDOR": gas, "ID_COMBUSTIBLE": 3, "NUMERO_MANGUERA": "M1"})[0]
    d_gas = max(d["ID_DISPENSADOR"] for d in e.db["DISPENSADOR"])
    assert e.guardar(ADM_EST, "DISPENSADOR", "EDITAR", {"ID_COMBUSTIBLE": 2}, d_gas)[0]        # otra gasolina: sí
    assert not e.guardar(ADM_EST, "DISPENSADOR", "EDITAR", {"ID_COMBUSTIBLE": 4}, d_gas)[0]    # diésel: no
    assert e.guardar(ADM_EST, "DISPENSADOR", "CREAR", {"ID_SURTIDOR": die, "ID_COMBUSTIBLE": 4, "NUMERO_MANGUERA": "D1"})[0]
    assert e.guardar(ADM_EST, "DISPENSADOR", "CREAR", {"ID_SURTIDOR": gnv, "ID_COMBUSTIBLE": 5, "NUMERO_MANGUERA": "G1"})[0]
    # la capacidad no baja de la existencia actual
    e.db["EXISTENCIA_SURTIDOR"].append({"ID_EXISTENCIA": e.nid("EXISTENCIA_SURTIDOR", "ID_EXISTENCIA"), "ID_SURTIDOR": die,
                                         "ID_COMBUSTIBLE": 4, "CANTIDAD_DISPONIBLE": 8000.0, "FECHA_ACTUALIZACION": datetime.now()})
    assert not e.guardar(ADM_EST, "SURTIDOR", "EDITAR", {"CAPACIDAD_MAXIMA": 5000.0}, die)[0]
    assert e.guardar(ADM_EST, "SURTIDOR", "EDITAR", {"CAPACIDAD_MAXIMA": 9000.0}, die)[0]
    # un surtidor recién creado (solo mediciones en 0) se puede eliminar
    assert e.guardar(ADM_EST, "SURTIDOR", "CREAR", {"ID_ESTACION": 1, "FAMILIA": "DIESEL", "CAPACIDAD_MAXIMA": 1000})[0]
    nuevo = max(s["ID_SURTIDOR"] for s in e.db["SURTIDOR"])
    assert e.guardar(ADM_EST, "SURTIDOR", "ELIMINAR", {}, nuevo)[0]
    assert not e.where("EXISTENCIA_SURTIDOR", ID_SURTIDOR=nuevo)
