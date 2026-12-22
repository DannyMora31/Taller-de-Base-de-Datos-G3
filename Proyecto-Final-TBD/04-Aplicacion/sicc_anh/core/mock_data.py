"""Datos de demostración (Bolivia) para el Modo Demo, con el esquema REAL de 29 tablas.

Se construye la infraestructura, las personas, vehículos, reglas y usuarios, y luego se
GENERA EL HISTORIAL de ventas y despachos ejecutando el mismo motor que replica a
PKG_OPERACIONES (igual que se hará la carga masiva en Oracle): así los cupos, precios,
alertas y auditoría del demo son coherentes entre sí.

Todos los valores de reglas y precios son EJEMPLOS del proyecto, no valores oficiales.
"""

from __future__ import annotations

import random
from datetime import date, datetime, timedelta

from core.demo_engine import COLS, DemoEngine, hash_clave

CLAVE_DEMO = "Demo2026!"   # contraseña de TODOS los usuarios del Modo Demo (solo para demostración)

NOMBRES = [
    "Carlos", "María", "Luis", "Ana", "Pedro", "Rosa", "Jorge", "Elena", "Diego", "Sofía", "Marco", "Lucía", "Javier",
    "Carmen", "Ricardo", "Patricia", "Fernando", "Gabriela", "Óscar", "Verónica", "Daniel", "Silvia", "Raúl", "Paola",
    "Héctor", "Claudia", "Mario", "Andrea", "Walter", "Mónica", "Freddy", "Karen", "Edgar", "Nancy", "Julio", "Teresa",
]
APELLIDOS = [
    "Mamani", "Quispe", "Flores", "Rojas", "Choque", "Vargas", "Condori", "Gutiérrez", "Mendoza", "Ticona", "Huanca",
    "Villca", "Apaza", "Copa", "Callisaya", "Ramos", "Torrez", "Vega", "Salvatierra", "Justiniano", "Antelo", "Suárez",
    "Peredo", "Claure", "Arce", "Lazcano", "Camacho", "Aguilar", "Pinto", "Soliz",
]

ESTACIONES = [
    ("ESTACION CENTRAL LA PAZ", "Av. 16 de Julio 1450", "LA PAZ", "LA PAZ", -16.4958, -68.1336),
    ("ESTACION SOPOCACHI", "Av. 20 de Octubre 2210", "LA PAZ", "LA PAZ", -16.5078, -68.1295),
    ("ESTACION EQUIPETROL", "Av. San Martín 480", "SANTA CRUZ", "SANTA CRUZ", -17.7603, -63.1980),
    ("ESTACION BLANCO GALINDO", "Av. Blanco Galindo km 2", "COCHABAMBA", "COCHABAMBA", -17.3938, -66.1570),
    ("ESTACION ORURO NORTE", "Av. Villarroel 300", "ORURO", "ORURO", -17.9647, -67.1060),
    ("ESTACION TARIJA CENTRO", "Calle Bolívar 150", "TARIJA", "TARIJA", -21.5355, -64.7296),
]
PLANTAS = [
    ("PLANTA SENKATA", "El Alto, La Paz", 5_000_000),
    ("PLANTA PALMASOLA", "Santa Cruz de la Sierra", 6_000_000),
    ("PLANTA VALLE HERMOSO", "Cochabamba", 4_000_000),
]


def _d(texto: str) -> date:
    return date.fromisoformat(texto)


def construir_demo(semilla: int = 2026, dias_historial: int = 30, hoy: date | None = None) -> DemoEngine:
    """Crea el motor demo con catálogos, infraestructura, usuarios e historial de operaciones."""
    rnd = random.Random(semilla)
    hoy = hoy or date.today()
    inicio_reglas = hoy - timedelta(days=dias_historial + 11)
    eng = DemoEngine()
    db = eng.db

    # ---- Catálogos -----------------------------------------------------------------
    for i, (t, g, f) in enumerate(
        [("GASOLINA NORMAL", "LIQUIDO", "GASOLINA"), ("GASOLINA ESPECIAL", "LIQUIDO", "GASOLINA"),
         ("GASOLINA PREMIUM", "LIQUIDO", "GASOLINA"), ("DIESEL", "LIQUIDO", "DIESEL"), ("GNV", "GAS", "GNV")], start=1):
        db["COMBUSTIBLE"].append({"ID_COMBUSTIBLE": i, "TIPO": t, "ESTADO": "ACTIVO", "GRUPO": g, "FAMILIA": f})
    for i, (n, ds) in enumerate(
        [("AUTOMOVIL", "Automóvil, vagoneta o camioneta liviana"), ("MOTOCICLETA", "Motocicleta"), ("CAMION", "Camión de carga pesada"),
         ("MINIBUS", "Minibús o microbús de transporte"), ("CAMIONETA", "Camioneta de carga liviana")], start=1):
        db["TIPO_VEHICULO"].append({"ID_TIPO_VEHICULO": i, "NOMBRE": n, "DESCRIPCION": ds})
    db["TIPO_SERVICIO"] += [
        {"ID_TIPO_SERVICIO": 1, "NOMBRE": "PARTICULAR", "TIPO": "PRIVADO"},
        {"ID_TIPO_SERVICIO": 2, "NOMBRE": "TRANSPORTE PUBLICO", "TIPO": "PUBLICO"},
    ]

    # ---- Reglas (valores de ejemplo) -------------------------------------------------
    def regla(nombre: str, desc: str) -> int:
        rid = eng.nid("REGLA", "ID_REGLA")
        db["REGLA"].append({"ID_REGLA": rid, "NOMBRE": nombre, "DESCRIPCION": desc})
        return rid

    db["REGLA_PRECIO"] += [
        {"ID_REGLA_PRECIO": 1, "ID_REGLA": regla("PRECIO GASOLINA NORMAL", "Precio subvencionado de la gasolina normal"),
         "ID_COMBUSTIBLE": 1, "PRECIO_SUBVENCIONADO": 3.74, "FECHA_INICIO": inicio_reglas, "FECHA_FIN": None},
        {"ID_REGLA_PRECIO": 2, "ID_REGLA": regla("PRECIO DIESEL", "Precio subvencionado del diésel"),
         "ID_COMBUSTIBLE": 4, "PRECIO_SUBVENCIONADO": 3.72, "FECHA_INICIO": inicio_reglas, "FECHA_FIN": None},
    ]
    cupos = [  # (tipo vehículo, tipo servicio, cantidad, nombre)
        (1, 1, 40, "CUPO AUTO PARTICULAR"), (2, 1, 15, "CUPO MOTO PARTICULAR"), (1, 2, 100, "CUPO AUTO PUBLICO"),
        (3, 2, 200, "CUPO CAMION PUBLICO"), (4, 2, 150, "CUPO MINIBUS PUBLICO"), (5, 1, 60, "CUPO CAMIONETA PARTICULAR"),
    ]
    for i, (tv, ts, cant, nombre) in enumerate(cupos, start=1):
        db["REGLA_CUPO"].append({
            "ID_REGLA_CUPO": i, "ID_REGLA": regla(nombre, f"Cupo líquido semanal: {nombre.lower()}"), "ID_TIPO_VEHICULO": tv,
            "PERIODO_DIAS": 7, "CANTIDAD_MAXIMA": cant, "FECHA_INICIO": inicio_reglas, "FECHA_FIN": None,
            "ID_TIPO_SERVICIO": ts, "GRUPO": "LIQUIDO",
        })
    db["REGLA_BIDON"].append({
        "ID_REGLA_BIDON": 1, "ID_REGLA": regla("BIDON", "Tope y subvención de la venta en bidón"), "PERIODO_DIAS": 7,
        "ESTADO_SUBVENCION": "ACTIVA", "FECHA_INICIO": inicio_reglas, "FECHA_FIN": None, "CANTIDAD_TOPE": 60, "CANTIDAD_SUBVENCIONADA": 20,
    })
    base_usd = {1: 1.25, 2: 1.50, 3: 1.75, 4: 1.40, 5: 0.40}
    d = inicio_reglas
    while d <= hoy:
        for idc, usd in base_usd.items():
            v = round(usd * (1 + 0.03 * ((d - inicio_reglas).days // 7)), 4)
            db["PRECIO_DIARIO_REFERENCIA"].append({
                "ID_PRECIO_DIARIO": eng.nid("PRECIO_DIARIO_REFERENCIA", "ID_PRECIO_DIARIO"), "ID_COMBUSTIBLE": idc, "FECHA": d,
                "TIPO_CAMBIO_DOLAR": 6.96, "PRECIO_INTERNACIONAL_USD": v, "PRECIO_INTERNACIONAL_BS": round(v * 6.96, 4),
            })
        d += timedelta(days=7)

    # ---- Estaciones, surtidores, dispensadores ----------------------------------------
    t_inicio_hist = datetime.combine(hoy - timedelta(days=dias_historial + 1), datetime.min.time()).replace(hour=6)
    for i, (n, dire, ciu, dep, lat, lon) in enumerate(ESTACIONES, start=1):
        db["ESTACION_SERVICIO"].append({
            "ID_ESTACION": i, "NOMBRE": n, "DIRECCION": dire, "CIUDAD": ciu, "DEPARTAMENTO": dep, "LATITUD": lat, "LONGITUD": lon, "ESTADO": "ACTIVO",
        })
        for cap, mangueras in ((40000, [("M1", 1), ("M2", 4)]), (40000, [("M1", 1), ("M2", 2), ("M3", 3)]), (None, [("M1", 5)])):
            ids = eng.nid("SURTIDOR", "ID_SURTIDOR")
            db["SURTIDOR"].append({"ID_SURTIDOR": ids, "ID_ESTACION": i, "ESTADO": "ACTIVO", "CAPACIDAD_MAXIMA": cap})
            for num, idc in mangueras:
                db["DISPENSADOR"].append({
                    "ID_DISPENSADOR": eng.nid("DISPENSADOR", "ID_DISPENSADOR"), "ID_SURTIDOR": ids, "ID_COMBUSTIBLE": idc,
                    "NUMERO_MANGUERA": num, "ESTADO": "ACTIVO",
                })
                if cap is not None:
                    db["EXISTENCIA_SURTIDOR"].append({
                        "ID_EXISTENCIA": eng.nid("EXISTENCIA_SURTIDOR", "ID_EXISTENCIA"), "ID_SURTIDOR": ids, "ID_COMBUSTIBLE": idc,
                        "CANTIDAD_DISPONIBLE": rnd.choice([7000, 9000, 11000, 13000]), "FECHA_ACTUALIZACION": t_inicio_hist,
                    })
    for i, (n, ub, cap) in enumerate(PLANTAS, start=1):
        db["PLANTA_ALMACENAMIENTO"].append({"ID_PLANTA": i, "NOMBRE": n, "UBICACION": ub, "CAPACIDAD_MAXIMA": cap})
        for idc, frac in ((1, 0.40), (2, 0.10), (3, 0.05), (4, 0.30), (5, 0.05)):
            db["EXISTENCIA_PLANTA"].append({
                "ID_EXISTENCIA_PLANTA": eng.nid("EXISTENCIA_PLANTA", "ID_EXISTENCIA_PLANTA"), "ID_PLANTA": i, "ID_COMBUSTIBLE": idc,
                "CANTIDAD_DISPONIBLE": round(cap * frac * rnd.uniform(0.7, 0.95), 2), "FECHA_ACTUALIZACION": datetime.now() - timedelta(hours=rnd.randint(2, 30)),
            })

    # ---- Personas ------------------------------------------------------------------------
    nombres_usados: set[tuple[str, str]] = set()

    def nueva_persona(ci: str) -> dict:
        while True:
            n, a1, a2 = rnd.choice(NOMBRES), rnd.choice(APELLIDOS), rnd.choice(APELLIDOS)
            if (n, f"{a1} {a2}") not in nombres_usados:
                nombres_usados.add((n, f"{a1} {a2}"))
                break
        p = {
            "CI": ci, "NOMBRE": n.upper(), "APELLIDO": f"{a1} {a2}".upper(), "TELEFONO": str(70000000 + rnd.randint(0, 999999)),
            "CORREO": None, "ESTADO": "ACTIVO", "DIRECCION": None, "HUELLA_DIGITAL": f"HUELLA-{ci}".encode(),
        }
        db["PERSONA"].append(p)
        return p

    ci_staff = [str(3000001 + i) for i in range(30)]
    for ci in ci_staff:
        nueva_persona(ci)
    ci_pers = [str(1000001 + i) for i in range(230)]
    for ci in ci_pers:
        nueva_persona(ci)

    # ---- Transporte ------------------------------------------------------------------------
    db["EMPRESA_TRANSPORTE"] += [
        {"ID_EMPRESA": 1, "NOMBRE": "TRANSPORTES ANDINOS SRL", "NIT": "1020304050", "TELEFONO": "22000000", "DIRECCION": "El Alto", "ESTADO": "ACTIVO"},
        {"ID_EMPRESA": 2, "NOMBRE": "CISTERNAS DEL ORIENTE SA", "NIT": "2030405060", "TELEFONO": "33000000", "DIRECCION": "Santa Cruz", "ESTADO": "ACTIVO"},
    ]
    for i in range(1, 5):
        db["CONDUCTOR"].append({"ID_CONDUCTOR": i, "LICENCIA": f"LIC-{ci_staff[20 + i]}", "ESTADO": "ACTIVO", "CI": ci_staff[20 + i]})
    for i in range(1, 7):
        db["CISTERNA"].append({
            "PLACA_CISTERNA": f"CIS-{i:03d}", "ID_EMPRESA": 1 if i <= 3 else 2, "ID_CONDUCTOR": (i - 1) % 4 + 1,
            "CAPACIDAD_COMBUSTIBLE": 30000, "ESTADO": "ACTIVO", "UNIDAD_MEDIDA": "LITRO",
        })

    # ---- Vehículos y RUAT --------------------------------------------------------------------
    modelos = {
        1: [("TOYOTA", "COROLLA", 50), ("NISSAN", "SENTRA", 45), ("SUZUKI", "SWIFT", 40), ("KIA", "RIO", 43), ("HYUNDAI", "ACCENT", 45)],
        2: [("HONDA", "CG 150", 12), ("YAMAHA", "YBR 125", 11), ("SUZUKI", "GN 125", 10)],
        3: [("VOLVO", "FH 440", 300), ("SCANIA", "R 450", 320), ("MERCEDES", "ACTROS", 280)],
        4: [("TOYOTA", "COASTER", 90), ("NISSAN", "URVAN", 70)],
        5: [("TOYOTA", "HILUX", 80), ("NISSAN", "FRONTIER", 75)],
    }
    placa_n = 0
    sufijos = ["ABC", "BCD", "CDE", "DEF", "EFG", "FGH", "GHI", "HIJ", "LPZ", "SCZ", "CBB", "ORU", "TJA"]
    propietarios_veh = rnd.sample(ci_pers[:200], 200)
    vehiculos_de: dict[str, list[str]] = {}
    for idx, ci in enumerate(propietarios_veh):
        tv = rnd.choices([1, 2, 3, 4, 5], weights=[48, 18, 8, 10, 16])[0]
        ts = 2 if (tv in (3, 4) or (tv == 1 and rnd.random() < 0.22)) else 1
        marca, modelo, tanque = rnd.choice(modelos[tv])
        if tv in (3, 4) and rnd.random() < 0.85:
            idc = 4
        elif tv == 1 and rnd.random() < 0.10:
            idc = 5
        else:
            idc = rnd.choices([1, 2, 3], weights=[78, 14, 8])[0]
        placa_n += 1
        placa = f"{1000 + placa_n}{sufijos[placa_n % len(sufijos)]}"
        db["VEHICULO"].append({"PLACA_VEHICULO": placa, "CI": ci, "ID_TIPO_VEHICULO": tv, "ESTADO": "ACTIVO"})
        ci_ruat = ci
        if idx in (7, 31, 77):    # propietario RUAT distinto del registrado -> alerta PROPIETARIO_NO_COINCIDE
            ci_ruat = ci_pers[210 + (idx % 10)]
        db["RUAT"].append({
            "ID_RUAT": placa_n, "PLACA_VEHICULO": placa, "MARCA": marca, "MODELO": modelo, "ANIO": rnd.randint(2008, 2024), "COLOR": None,
            "CAPACIDAD_TANQUE": tanque, "FECHA_REGISTRO": date(2020, 1, 1), "ESTADO_REGISTRO": "ACTIVO", "ID_TIPO_SERVICIO": ts,
            "CI_PROPIETARIO": ci_ruat, "ID_COMBUSTIBLE": idc, "CILINDRADA": None,
        })
        vehiculos_de.setdefault(ci, []).append(placa)

    # ---- Usuarios del sistema --------------------------------------------------------------------
    cuentas = [
        ("admin_anh", "ADMIN_SISTEMA", None, None), ("supervisor_anh", "SUPERVISOR_ANH", None, None), ("auditor_anh", "AUDITOR", None, None),
        ("admin_estacion", "ADMIN_ESTACION", 1, None), ("cajero_lpz", "CAJERO", 1, None), ("resp_senkata", "RESP_DESPACHO", None, 1),
        ("cajero_lpz2", "CAJERO", 1, None), ("admin_sopocachi", "ADMIN_ESTACION", 2, None), ("cajero_sopocachi", "CAJERO", 2, None),
        ("cajero_scz", "CAJERO", 3, None), ("cajero_cbba", "CAJERO", 4, None), ("cajero_oruro", "CAJERO", 5, None),
        ("cajero_tarija", "CAJERO", 6, None), ("resp_palmasola", "RESP_DESPACHO", None, 2), ("resp_valle", "RESP_DESPACHO", None, 3),
    ]
    clave_hash = hash_clave(CLAVE_DEMO)
    for i, (usr, rol, ide, idp) in enumerate(cuentas, start=1):
        db["USUARIO_SISTEMA"].append({
            "ID_USUARIO": i, "CI": ci_staff[i - 1], "NOMBRE_USUARIO": usr, "CLAVE_HASH": clave_hash,
            "ROL": rol, "ESTADO": "ACTIVO", "INTENTOS_FALLIDOS": 0, "FECHA_ULTIMO_ACCESO": None, "ID_ESTACION": ide, "ID_PLANTA": idp,
            "FECHA_CREACION": hoy - timedelta(days=60), "FECHA_CAMBIO_CLAVE": hoy - timedelta(days=60),
        })

    _generar_historial(eng, rnd, hoy, dias_historial, ci_pers, vehiculos_de)
    return eng


def _generar_historial(eng: DemoEngine, rnd: random.Random, hoy: date, dias: int, ci_pers: list[str], vehiculos_de: dict[str, list[str]]) -> None:
    db = eng.db
    cajeros: dict[int, list[int]] = {}
    for u in db["USUARIO_SISTEMA"]:
        if u["ROL"] == "CAJERO":
            cajeros.setdefault(u["ID_ESTACION"], []).append(u["ID_USUARIO"])
    resp_planta = {u["ID_PLANTA"]: u["ID_USUARIO"] for u in db["USUARIO_SISTEMA"] if u["ROL"] == "RESP_DESPACHO"}
    ruat = {r["PLACA_VEHICULO"]: r for r in db["RUAT"]}
    disp_por_est: dict[int, list[dict]] = {}
    surt_est = {s["ID_SURTIDOR"]: s["ID_ESTACION"] for s in db["SURTIDOR"]}
    for dsp in db["DISPENSADOR"]:
        disp_por_est.setdefault(surt_est[dsp["ID_SURTIDOR"]], []).append(dsp)
    pares_liquidos = [(s["ID_SURTIDOR"], dsp["ID_COMBUSTIBLE"], s["ID_ESTACION"]) for s in db["SURTIDOR"] if s["CAPACIDAD_MAXIMA"] for dsp in db["DISPENSADOR"] if dsp["ID_SURTIDOR"] == s["ID_SURTIDOR"]]
    planta_de_est = {1: 1, 2: 1, 3: 2, 4: 3, 5: 1, 6: 3}
    sin_vehiculo = [c for c in ci_pers if c not in vehiculos_de]
    duenos = list(vehiculos_de.keys())
    est_pesos = [26, 14, 22, 16, 10, 12]

    for k in range(dias, 0, -1):
        dia = hoy - timedelta(days=k)
        # Despachos semanales por surtidor/combustible
        for ids, idc, ide in pares_liquidos:
            if (dia.toordinal() + ide + idc) % 7 == 0:
                planta = planta_de_est[ide]
                cant = rnd.choice([3000, 3500, 4000, 4500, 5000])
                hora = datetime.combine(dia, datetime.min.time()).replace(hour=rnd.randint(7, 10), minute=rnd.randint(0, 59))
                eng._procesar_despacho(resp_planta[planta], planta, f"CIS-{rnd.randint(1, 6):03d}", ids, idc, float(cant), hora)
        # Ventas del día
        n_ops = max(20, int(rnd.gauss(46 if dia.weekday() < 5 else 34, 7)))
        horas = sorted(rnd.uniform(6, 21.5) for _ in range(n_ops))
        for h in horas:
            ide = rnd.choices(range(1, 7), weights=est_pesos)[0]
            cajero = rnd.choice(cajeros[ide])
            t = datetime.combine(dia, datetime.min.time()) + timedelta(hours=h)
            r = rnd.random()
            try:
                if r < 0.07 and sin_vehiculo:                         # venta en bidón
                    ci = rnd.choice(sin_vehiculo)
                    disp = rnd.choice([x for x in disp_por_est[ide] if x["ID_COMBUSTIBLE"] in (1, 4)])
                    eng._procesar_venta(cajero, disp["ID_DISPENSADOR"], ci, None, float(rnd.choice([10, 15, 20, 25, 30, 40])), 1, t, True)
                    continue
                ci = rnd.choice(duenos)
                placa = rnd.choice(vehiculos_de[ci])
                rt = ruat[placa]
                cands = [x for x in disp_por_est[ide] if x["ID_COMBUSTIBLE"] == rt["ID_COMBUSTIBLE"]]
                disp = cands[0]
                tanque = rt["CAPACIDAD_TANQUE"]
                cant = round(tanque * rnd.uniform(0.45, 0.95), 1)
                huella = 0 if rnd.random() < 0.04 else 1
                comprador = ci
                if r < 0.10:                                           # compra con un vehículo ajeno
                    comprador = rnd.choice(duenos)
                elif r < 0.12:                                         # carga superior al tanque
                    cant = round(tanque * rnd.uniform(1.1, 1.4), 1)
                res = eng._procesar_venta(cajero, disp["ID_DISPENSADOR"], comprador, placa, cant, huella, t, True)
                if r > 0.985 and res["estado"] == "OK":                # compra simultánea en otro dispensador
                    otro = [x for x in disp_por_est[ide] if x["ID_DISPENSADOR"] != disp["ID_DISPENSADOR"] and x["ID_COMBUSTIBLE"] in (1, 4)]
                    if otro:
                        eng._procesar_venta(cajero, otro[0]["ID_DISPENSADOR"], comprador, None, 10.0, 1, t + timedelta(minutes=2), True)
            except Exception:       # una operación inválida del generador no debe impedir iniciar el demo
                continue

    # Estado de algunas alertas antiguas (revisadas / descartadas)
    limite = datetime.combine(hoy - timedelta(days=5), datetime.min.time())
    for a in db["ALERTA"]:
        if a["FECHA_HORA"] < limite:
            x = rnd.random()
            a["ESTADO"] = "REVISADA" if x < 0.45 else ("DESCARTADA" if x < 0.60 else "PENDIENTE")


__all__ = ["construir_demo", "CLAVE_DEMO", "COLS"]
