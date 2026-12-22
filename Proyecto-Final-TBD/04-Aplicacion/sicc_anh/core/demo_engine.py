"""Motor del Modo Demo del SICC.

En producción, TODA esta lógica vive en Oracle:
  * PKG_OPERACIONES.registrar_venta / registrar_despacho   (reglas de negocio)
  * PKG_API                                                 (sesión, permisos, consultas, altas y cambios)

Este módulo replica ese comportamiento en memoria, con las MISMAS tablas y columnas
del esquema real (29 tablas), únicamente para poder presentar y probar la interfaz
cuando la base de datos no está encendida. La interfaz nunca calcula cupos, precios
ni permisos por su cuenta: siempre pide el resultado al motor (demo) o a Oracle.
"""

from __future__ import annotations

import hashlib
import json
import math
import secrets
from datetime import date, datetime, timedelta
from typing import Any

import pandas as pd

from core.config import ESCRITURA, LECTURA, OPERACIONES, ROLES

MINUTOS_SIMULTANEO = 5
MAX_INTENTOS = 5

# Columnas reales de cada tabla (para construir DataFrames aun cuando estén vacías)
COLS: dict[str, list[str]] = {
    "PERSONA": ["CI", "NOMBRE", "APELLIDO", "TELEFONO", "CORREO", "ESTADO", "DIRECCION", "HUELLA_DIGITAL"],
    "EMPRESA_TRANSPORTE": ["ID_EMPRESA", "NOMBRE", "NIT", "TELEFONO", "DIRECCION", "ESTADO"],
    "PLANTA_ALMACENAMIENTO": ["ID_PLANTA", "NOMBRE", "UBICACION", "CAPACIDAD_MAXIMA"],
    "COMBUSTIBLE": ["ID_COMBUSTIBLE", "TIPO", "ESTADO", "GRUPO", "FAMILIA"],
    "TIPO_VEHICULO": ["ID_TIPO_VEHICULO", "NOMBRE", "DESCRIPCION"],
    "TIPO_SERVICIO": ["ID_TIPO_SERVICIO", "NOMBRE", "TIPO"],
    "REGLA": ["ID_REGLA", "NOMBRE", "DESCRIPCION"],
    "ESTACION_SERVICIO": ["ID_ESTACION", "NOMBRE", "DIRECCION", "CIUDAD", "DEPARTAMENTO", "LATITUD", "LONGITUD", "ESTADO"],
    "USUARIO_SISTEMA": [
        "ID_USUARIO", "CI", "NOMBRE_USUARIO", "CLAVE_HASH", "ROL", "ESTADO", "INTENTOS_FALLIDOS",
        "FECHA_ULTIMO_ACCESO", "ID_ESTACION", "ID_PLANTA", "FECHA_CREACION", "FECHA_CAMBIO_CLAVE",
    ],
    "CONDUCTOR": ["ID_CONDUCTOR", "LICENCIA", "ESTADO", "CI"],
    "CISTERNA": ["PLACA_CISTERNA", "ID_EMPRESA", "ID_CONDUCTOR", "CAPACIDAD_COMBUSTIBLE", "ESTADO", "UNIDAD_MEDIDA"],
    "EXISTENCIA_PLANTA": ["ID_EXISTENCIA_PLANTA", "ID_PLANTA", "ID_COMBUSTIBLE", "CANTIDAD_DISPONIBLE", "FECHA_ACTUALIZACION"],
    "VEHICULO": ["PLACA_VEHICULO", "CI", "ID_TIPO_VEHICULO", "ESTADO"],
    "RUAT": [
        "ID_RUAT", "PLACA_VEHICULO", "MARCA", "MODELO", "ANIO", "COLOR", "CAPACIDAD_TANQUE", "FECHA_REGISTRO",
        "ESTADO_REGISTRO", "ID_TIPO_SERVICIO", "CI_PROPIETARIO", "ID_COMBUSTIBLE", "CILINDRADA",
    ],
    "REGLA_PRECIO": ["ID_REGLA_PRECIO", "ID_REGLA", "ID_COMBUSTIBLE", "PRECIO_SUBVENCIONADO", "FECHA_INICIO", "FECHA_FIN"],
    "REGLA_CUPO": [
        "ID_REGLA_CUPO", "ID_REGLA", "ID_TIPO_VEHICULO", "PERIODO_DIAS", "CANTIDAD_MAXIMA", "FECHA_INICIO",
        "FECHA_FIN", "ID_TIPO_SERVICIO", "GRUPO",
    ],
    "REGLA_BIDON": [
        "ID_REGLA_BIDON", "ID_REGLA", "PERIODO_DIAS", "ESTADO_SUBVENCION", "FECHA_INICIO", "FECHA_FIN",
        "CANTIDAD_TOPE", "CANTIDAD_SUBVENCIONADA",
    ],
    "SURTIDOR": ["ID_SURTIDOR", "ID_ESTACION", "ESTADO", "CAPACIDAD_MAXIMA"],
    "PRECIO_DIARIO_REFERENCIA": [
        "ID_PRECIO_DIARIO", "ID_COMBUSTIBLE", "FECHA", "TIPO_CAMBIO_DOLAR", "PRECIO_INTERNACIONAL_USD",
        "PRECIO_INTERNACIONAL_BS",
    ],
    "EXISTENCIA_SURTIDOR": ["ID_EXISTENCIA", "ID_SURTIDOR", "ID_COMBUSTIBLE", "CANTIDAD_DISPONIBLE", "FECHA_ACTUALIZACION"],
    "DISPENSADOR": ["ID_DISPENSADOR", "ID_SURTIDOR", "ID_COMBUSTIBLE", "NUMERO_MANGUERA", "ESTADO"],
    "DESPACHO": [
        "ID_DESPACHO", "ID_PLANTA", "PLACA_CISTERNA", "ID_SURTIDOR", "ID_COMBUSTIBLE", "CANTIDAD", "FECHA_HORA",
        "ESTADO", "ID_USUARIO",
    ],
    "VENTA": [
        "ID_VENTA", "ID_DISPENSADOR", "PLACA_VEHICULO", "ID_REGLA_CUPO", "ID_REGLA_PRECIO", "FECHA_HORA",
        "CANTIDAD", "TIPO_PRECIO", "HUELLA_VERIFICADA", "MONTO_TOTAL", "PRECIO_UNITARIO", "ID_PRECIO_DIARIO",
        "CI_COMPRADOR", "ID_REGLA_BIDON", "ID_USUARIO",
    ],
    "ALERTA": ["ID_ALERTA", "PLACA_VEHICULO", "ID_VENTA", "TIPO_ALERTA", "DESCRIPCION", "FECHA_HORA", "ESTADO", "CI"],
    "AUDITORIA_GENERAL": ["ID_AUDITORIA", "CI", "ACCION", "ID_REGISTRO_AFECTADO", "FECHA_HORA", "IP_ORIGEN", "MODULO"],
    "AUDITORIA_REGLA": ["ID_AUDITORIA_REGLA", "ID_REGLA", "DATOS_NUEVOS", "DATOS_ANTERIORES", "ID_AUDITORIA"],
    "AUDITORIA_VENTA": ["ID_AUDITORIA_VENTA", "ID_VENTA", "DATOS_NUEVOS", "DATOS_ANTERIORES", "ID_AUDITORIA"],
    "AUDITORIA_DESPACHO": ["ID_AUDITORIA_DESPACHO", "ID_DESPACHO", "DATOS_NUEVOS", "DATOS_ANTERIORES", "ID_AUDITORIA"],
}


class ApiError(Exception):
    """Error de negocio o de permisos devuelto por la capa PL/SQL (equivale a ORA-20xxx)."""

    def __init__(self, codigo: int, mensaje: str) -> None:
        super().__init__(mensaje)
        self.codigo = codigo
        self.mensaje = mensaje


# ----------------------------------------------------------------------
# Claves: hash con sal (en Oracle lo hace PKG_API con STANDARD_HASH / DBMS_CRYPTO)
# ----------------------------------------------------------------------
def hash_clave(clave: str, sal: str | None = None) -> str:
    sal = sal or secrets.token_hex(8)
    digest = hashlib.sha256((sal + clave).encode("utf-8")).hexdigest()
    return f"SHA256:{sal}:{digest}"


def verificar_clave(clave: str, almacenado: str) -> bool:
    try:
        algoritmo, sal, digest = str(almacenado).split(":")
    except ValueError:
        return False
    if algoritmo != "SHA256":
        return False
    return hash_clave(clave, sal).split(":")[2] == digest


def mask_ci(ci: Any) -> Any:
    if ci is None or (isinstance(ci, float) and math.isnan(ci)):
        return ci
    s = str(ci)
    return ("*" * max(0, len(s) - 3)) + s[-3:]


def _num(v: Any) -> Any:
    """Las claves llegan como texto desde PKG_API (VARCHAR2); el motor usa enteros cuando corresponde."""
    try:
        return int(str(v).strip())
    except (TypeError, ValueError):
        return v


def unidad_de_grupo(grupo: str) -> str:
    return "m³" if grupo == "GAS" else "L"


def _ts(d: date) -> datetime:
    return datetime(d.year, d.month, d.day)


def inicio_bloque(inicio: date, periodo: int, dia: date) -> date:
    """Primer día del bloque fijo (contado desde la fecha de inicio de la regla) que contiene a `dia`."""
    return inicio + timedelta(days=((dia - inicio).days // periodo) * periodo)


class DemoEngine:
    """Base de datos en memoria con el esquema real y la lógica de PKG_OPERACIONES / PKG_API."""

    def __init__(self, db: dict[str, list[dict[str, Any]]] | None = None) -> None:
        self.db: dict[str, list[dict[str, Any]]] = db if db is not None else {t: [] for t in COLS}

    # ------------------------------------------------------------------
    # Utilidades
    # ------------------------------------------------------------------
    def rows(self, tabla: str) -> list[dict[str, Any]]:
        return self.db[tabla]

    def get(self, tabla: str, **eq: Any) -> dict[str, Any] | None:
        for r in self.db[tabla]:
            if all(r.get(k) == v for k, v in eq.items()):
                return r
        return None

    def where(self, tabla: str, **eq: Any) -> list[dict[str, Any]]:
        return [r for r in self.db[tabla] if all(r.get(k) == v for k, v in eq.items())]

    def nid(self, tabla: str, col: str) -> int:
        """Siguiente id, como una secuencia de Oracle: nunca reutiliza el id de una fila eliminada."""
        tope = getattr(self, "_ultimo_id", None)
        if tope is None:
            tope = self._ultimo_id = {}
        n = max(max((int(r[col]) for r in self.db[tabla]), default=0), tope.get((tabla, col), 0)) + 1
        tope[(tabla, col)] = n
        return n

    def df(self, tabla: str) -> pd.DataFrame:
        return pd.DataFrame(self.db[tabla], columns=COLS[tabla])

    def _grupo_por_dispensador(self) -> dict[int, str]:
        comb = {c["ID_COMBUSTIBLE"]: c["GRUPO"] for c in self.db["COMBUSTIBLE"]}
        return {d["ID_DISPENSADOR"]: comb[d["ID_COMBUSTIBLE"]] for d in self.db["DISPENSADOR"]}

    @staticmethod
    def _codigo_surtidor(id_surtidor: int) -> str:
        return f"SRT-{int(id_surtidor):03d}"

    def _nombre_persona(self, ci: Any) -> str:
        p = self.get("PERSONA", CI=ci)
        return f"{p['NOMBRE']} {p['APELLIDO']}" if p else ""

    # ------------------------------------------------------------------
    # Sesión (PKG_API.iniciar_sesion)
    # ------------------------------------------------------------------
    def _sesion(self, u: dict[str, Any]) -> dict[str, Any]:
        return {
            "ID_USUARIO": u["ID_USUARIO"],
            "CI": u["CI"],
            "NOMBRE_USUARIO": u["NOMBRE_USUARIO"],
            "NOMBRE_COMPLETO": self._nombre_persona(u["CI"]),
            "ROL": u["ROL"],
            "ID_ESTACION": u.get("ID_ESTACION"),
            "ID_PLANTA": u.get("ID_PLANTA"),
            "ESTADO": u["ESTADO"],
        }

    def iniciar_sesion(self, usuario: str, clave: str, now: datetime | None = None) -> tuple[str, str, dict[str, Any] | None]:
        now = now or datetime.now()
        u = next((r for r in self.db["USUARIO_SISTEMA"] if r["NOMBRE_USUARIO"].lower() == usuario.strip().lower()), None)
        generico = "Usuario o contraseña incorrectos."
        if not u:
            return "CREDENCIALES", generico, None
        if u["ESTADO"] == "BLOQUEADO":
            return "BLOQUEADO", "Cuenta bloqueada por intentos fallidos. Contacte al administrador.", None
        if u["ESTADO"] != "ACTIVO":
            return "INACTIVO", "Cuenta inactiva. Contacte al administrador.", None
        if not verificar_clave(clave, u["CLAVE_HASH"]):
            u["INTENTOS_FALLIDOS"] += 1
            if u["INTENTOS_FALLIDOS"] >= MAX_INTENTOS:
                u["ESTADO"] = "BLOQUEADO"
                return "BLOQUEADO", "Cuenta bloqueada por intentos fallidos. Contacte al administrador.", None
            return "CREDENCIALES", generico, None
        u["INTENTOS_FALLIDOS"] = 0
        u["FECHA_ULTIMO_ACCESO"] = now
        return "OK", "Sesión iniciada.", self._sesion(u)

    def sesion_demo(self, rol: str) -> dict[str, Any] | None:
        """Acceso rápido del Modo Demo: abre sesión con el primer usuario activo del rol."""
        u = next((r for r in self.db["USUARIO_SISTEMA"] if r["ROL"] == rol and r["ESTADO"] == "ACTIVO"), None)
        if not u:
            return None
        u["FECHA_ULTIMO_ACCESO"] = datetime.now()
        return self._sesion(u)

    def _usuario(self, id_usuario: int) -> dict[str, Any]:
        u = self.get("USUARIO_SISTEMA", ID_USUARIO=int(id_usuario))
        if not u or u["ESTADO"] != "ACTIVO":
            raise ApiError(20100, "Sesión inválida: usuario inexistente o inactivo.")
        return u

    # ------------------------------------------------------------------
    # Auditoría (equivale a los triggers y a PKG_API)
    # ------------------------------------------------------------------
    def _auditar(
        self, ci: Any, accion: str, id_reg: Any, modulo: str, fecha: datetime,
        nuevos: str | None = None, anteriores: str | None = None, detalle: str | None = None,
        id_ref: Any = None,
    ) -> None:
        id_aud = self.nid("AUDITORIA_GENERAL", "ID_AUDITORIA")
        self.db["AUDITORIA_GENERAL"].append(
            {"ID_AUDITORIA": id_aud, "CI": ci, "ACCION": accion, "ID_REGISTRO_AFECTADO": str(id_reg),
             "FECHA_HORA": fecha, "IP_ORIGEN": "10.0.0.15", "MODULO": modulo}
        )
        if detalle == "VENTA":
            self.db["AUDITORIA_VENTA"].append(
                {"ID_AUDITORIA_VENTA": self.nid("AUDITORIA_VENTA", "ID_AUDITORIA_VENTA"), "ID_VENTA": id_ref,
                 "DATOS_NUEVOS": nuevos, "DATOS_ANTERIORES": anteriores, "ID_AUDITORIA": id_aud}
            )
        elif detalle == "DESPACHO":
            self.db["AUDITORIA_DESPACHO"].append(
                {"ID_AUDITORIA_DESPACHO": self.nid("AUDITORIA_DESPACHO", "ID_AUDITORIA_DESPACHO"), "ID_DESPACHO": id_ref,
                 "DATOS_NUEVOS": nuevos, "DATOS_ANTERIORES": anteriores, "ID_AUDITORIA": id_aud}
            )
        elif detalle == "REGLA":
            self.db["AUDITORIA_REGLA"].append(
                {"ID_AUDITORIA_REGLA": self.nid("AUDITORIA_REGLA", "ID_AUDITORIA_REGLA"), "ID_REGLA": id_ref,
                 "DATOS_NUEVOS": nuevos, "DATOS_ANTERIORES": anteriores, "ID_AUDITORIA": id_aud}
            )

    @staticmethod
    def _kv(d: dict[str, Any]) -> str:
        return ";".join(f"{k}={'' if v is None else v}" for k, v in d.items())

    # ------------------------------------------------------------------
    # Reglas vigentes
    # ------------------------------------------------------------------
    def _regla_vigente(self, tabla: str, dia: date, **eq: Any) -> dict[str, Any] | None:
        cand = [
            r for r in self.db[tabla]
            if all(r[k] == v for k, v in eq.items())
            and r["FECHA_INICIO"] <= dia and (r["FECHA_FIN"] is None or r["FECHA_FIN"] >= dia)
        ]
        return max(cand, key=lambda r: r["FECHA_INICIO"]) if cand else None

    def _consumo_subv(self, ci: str, grupo: str, desde: date, hasta: date, grp: dict[int, str]) -> float:
        d0, d1 = _ts(desde), _ts(hasta)
        return sum(
            v["CANTIDAD"] for v in self.db["VENTA"]
            if v["CI_COMPRADOR"] == ci and v["TIPO_PRECIO"] == "SUBVENCIONADO"
            and grp.get(v["ID_DISPENSADOR"]) == grupo and d0 <= v["FECHA_HORA"] < d1
        )

    def _consumo_bidon(self, ci: str, desde: date, hasta: date, solo_subv: bool) -> float:
        d0, d1 = _ts(desde), _ts(hasta)
        return sum(
            v["CANTIDAD"] for v in self.db["VENTA"]
            if v["CI_COMPRADOR"] == ci and v["ID_REGLA_BIDON"] is not None
            and (not solo_subv or v["TIPO_PRECIO"] == "SUBVENCIONADO") and d0 <= v["FECHA_HORA"] < d1
        )

    def _vehiculo_referencia(self, ci: str, grupo: str) -> tuple[dict, dict] | None:
        """Vehículo de mayor tanque del grupo que sea del comprador en VEHICULO y en RUAT (y esté ACTIVO)."""
        comb = {c["ID_COMBUSTIBLE"]: c["GRUPO"] for c in self.db["COMBUSTIBLE"]}
        cand = []
        for r in self.db["RUAT"]:
            if r["CI_PROPIETARIO"] != ci or comb.get(r["ID_COMBUSTIBLE"]) != grupo:
                continue
            ve = self.get("VEHICULO", PLACA_VEHICULO=r["PLACA_VEHICULO"])
            if ve and ve["CI"] == ci and ve["ESTADO"] == "ACTIVO":
                cand.append((r, ve))
        if not cand:
            return None
        cand.sort(key=lambda x: (-x[0]["CAPACIDAD_TANQUE"], x[0]["PLACA_VEHICULO"]))
        return cand[0]

    def _cupo_persona(self, ci: str, grupo: str, dia: date, grp: dict[int, str]) -> dict[str, Any]:
        """Cupo de una persona en un grupo para el día dado (misma lógica que registrar_venta)."""
        info: dict[str, Any] = {
            "grupo": grupo, "tiene_regla": False, "id_regla_cupo": None, "cupo_asignado": 0.0, "periodo_dias": None,
            "consumido": 0.0, "saldo": 0.0, "bloque_desde": None, "bloque_hasta": None, "placa_referencia": None,
            "tipo_vehiculo": None, "tipo_servicio": None,
        }
        ref = self._vehiculo_referencia(ci, grupo)
        if not ref:
            return info
        ruat, veh = ref
        regla = self._regla_vigente(
            "REGLA_CUPO", dia, ID_TIPO_VEHICULO=veh["ID_TIPO_VEHICULO"], ID_TIPO_SERVICIO=ruat["ID_TIPO_SERVICIO"], GRUPO=grupo
        )
        info["placa_referencia"] = veh["PLACA_VEHICULO"]
        info["tipo_vehiculo"] = self.get("TIPO_VEHICULO", ID_TIPO_VEHICULO=veh["ID_TIPO_VEHICULO"])["NOMBRE"]
        info["tipo_servicio"] = self.get("TIPO_SERVICIO", ID_TIPO_SERVICIO=ruat["ID_TIPO_SERVICIO"])["NOMBRE"]
        if not regla:
            return info
        desde = inicio_bloque(regla["FECHA_INICIO"], regla["PERIODO_DIAS"], dia)
        hasta = desde + timedelta(days=regla["PERIODO_DIAS"])
        consumido = self._consumo_subv(ci, grupo, desde, hasta, grp)
        info.update(
            tiene_regla=True, id_regla_cupo=regla["ID_REGLA_CUPO"], cupo_asignado=float(regla["CANTIDAD_MAXIMA"]),
            periodo_dias=regla["PERIODO_DIAS"], consumido=round(consumido, 3),
            saldo=round(max(regla["CANTIDAD_MAXIMA"] - consumido, 0.0), 3), bloque_desde=desde, bloque_hasta=hasta,
        )
        return info

    # ------------------------------------------------------------------
    # PKG_OPERACIONES.registrar_venta
    # ------------------------------------------------------------------
    def _procesar_venta(
        self, id_usuario: int | None, id_dispensador: int, ci: str, placa: str | None, cantidad: float,
        huella_ok: int, fecha: datetime | None, persistir: bool,
    ) -> dict[str, Any]:
        if cantidad is None or cantidad <= 0:
            raise ApiError(20001, "La cantidad debe ser mayor que cero.")
        if huella_ok not in (0, 1):
            raise ApiError(20001, "p_huella_ok debe ser 0 o 1.")
        fecha = fecha or datetime.now()
        dia = fecha.date()
        es_bidon = placa is None or str(placa).strip() == ""
        placa = None if es_bidon else str(placa).strip().upper()

        disp = self.get("DISPENSADOR", ID_DISPENSADOR=id_dispensador)
        if not disp:
            raise ApiError(20002, "El dispensador no existe.")
        if disp["ESTADO"] != "ACTIVO":
            raise ApiError(20003, "El dispensador no esta activo.")
        comb = self.get("COMBUSTIBLE", ID_COMBUSTIBLE=disp["ID_COMBUSTIBLE"])
        grupo, id_comb = comb["GRUPO"], comb["ID_COMBUSTIBLE"]
        if not self.get("PERSONA", CI=ci):
            raise ApiError(20004, "La persona compradora no existe.")
        grp = self._grupo_por_dispensador()

        alertas: list[dict[str, Any]] = []   # {tipo, descripcion, ancla: 'VENTA'|'PLACA'|'CI'}
        res: dict[str, Any] = {
            "estado": None, "mensaje": None, "id_venta_1": None, "id_venta_2": None, "tramos": [],
            "alertas": [], "cupo_disponible": 0.0, "cupo_asignado": 0.0, "cantidad_aceptada": 0.0,
        }
        rechazado = 0.0
        sub_aplica = True
        limite_bidon = None
        id_bidon = None
        dueno = ci_ruat = tanque = None
        a_prop = a_comp = a_carga = a_huella = a_tope = False

        if not es_bidon:
            veh = self.get("VEHICULO", PLACA_VEHICULO=placa)
            if not veh:
                raise ApiError(20005, "El vehiculo no existe.")
            dueno = veh["CI"]
            ruat = self.get("RUAT", PLACA_VEHICULO=placa)
            if ruat:
                ci_ruat, tanque = ruat["CI_PROPIETARIO"], ruat["CAPACIDAD_TANQUE"]
            a_prop = ci_ruat is not None and ci_ruat != dueno
            a_comp = dueno != ci
            a_carga = tanque is not None and cantidad > tanque
            if a_carga:
                # Contrato: una carga mayor que el tanque (RUAT) se RECHAZA; no se guarda la venta, solo la alerta.
                u_med = unidad_de_grupo(grupo)
                alertas.append({"tipo": "CARGA_EXCEDE_TANQUE", "descripcion": f"Cantidad {cantidad:g} {u_med} mayor que la capacidad del tanque ({tanque:g} {u_med}). Venta rechazada.", "ancla": "PLACA"})
                res.update(
                    estado="RECHAZADA", alertas=alertas, capacidad_tanque=float(tanque),
                    mensaje=f"CARGA_EXCEDE_TANQUE: La cantidad ({cantidad:g} {u_med}) supera la capacidad del tanque ({tanque:g} {u_med}). La venta no se puede realizar.",
                )
                if persistir:
                    self._insertar_alertas(alertas, fecha, ci, placa, None)
                return res
            aceptada = float(cantidad)
        else:
            if grupo == "GAS":
                alertas.append({"tipo": "BIDON_NO_PERMITIDO", "descripcion": "Intento de venta de combustible GAS en bidon.", "ancla": "CI"})
                res.update(estado="RECHAZADA", mensaje="El GAS no se vende en bidon.", alertas=alertas)
                if persistir:
                    self._insertar_alertas(alertas, fecha, ci, None, None)
                return res
            rb = self._regla_vigente("REGLA_BIDON", dia)
            if not rb:
                alertas.append({"tipo": "BIDON_NO_PERMITIDO", "descripcion": "No existe regla de bidon vigente: la venta en bidon esta prohibida.", "ancla": "CI"})
                res.update(estado="RECHAZADA", mensaje="No hay regla de bidon vigente: venta en bidon prohibida.", alertas=alertas)
                if persistir:
                    self._insertar_alertas(alertas, fecha, ci, None, None)
                return res
            id_bidon = rb["ID_REGLA_BIDON"]
            b_desde = inicio_bloque(rb["FECHA_INICIO"], rb["PERIODO_DIAS"], dia)
            b_hasta = b_desde + timedelta(days=rb["PERIODO_DIAS"])
            b_rest = rb["CANTIDAD_TOPE"] - self._consumo_bidon(ci, b_desde, b_hasta, False)
            if b_rest <= 0:
                alertas.append({"tipo": "BIDON_TOPE_EXCEDIDO", "descripcion": f"Tope de bidon agotado en el periodo. Se pidio {cantidad:g}.", "ancla": "CI"})
                res.update(estado="RECHAZADA", mensaje="Tope de bidon agotado en el periodo.", alertas=alertas)
                if persistir:
                    self._insertar_alertas(alertas, fecha, ci, None, None)
                return res
            if cantidad > b_rest:
                aceptada, rechazado, a_tope = float(b_rest), float(cantidad - b_rest), True
            else:
                aceptada = float(cantidad)
            if rb["ESTADO_SUBVENCION"] == "ACTIVA":
                limite_bidon = max(rb["CANTIDAD_SUBVENCIONADA"] - self._consumo_bidon(ci, b_desde, b_hasta, True), 0.0)
            else:
                sub_aplica = False

        q_subv = 0.0
        id_regla_precio = id_regla_cupo = None
        precio_subv = None
        if sub_aplica:
            rp = self._regla_vigente("REGLA_PRECIO", dia, ID_COMBUSTIBLE=id_comb)
            if rp:
                id_regla_precio, precio_subv = rp["ID_REGLA_PRECIO"], rp["PRECIO_SUBVENCIONADO"]
                a_huella = huella_ok == 0
                cupo = self._cupo_persona(ci, grupo, dia, grp)
                res["cupo_asignado"] = cupo["cupo_asignado"]
                if cupo["tiene_regla"]:
                    id_regla_cupo = cupo["id_regla_cupo"]
                    res["cupo_disponible"] = cupo["saldo"]
                    if huella_ok == 1:
                        q_subv = min(aceptada, cupo["saldo"])
                        if es_bidon:
                            q_subv = min(q_subv, limite_bidon)
        q_int = aceptada - q_subv
        res["cantidad_aceptada"] = aceptada

        id_pd = precio_int = None
        if q_int > 0:
            pd_row = max(
                (r for r in self.db["PRECIO_DIARIO_REFERENCIA"] if r["ID_COMBUSTIBLE"] == id_comb and r["FECHA"] <= dia),
                key=lambda r: r["FECHA"], default=None,
            )
            if not pd_row:
                raise ApiError(20010, "No existe precio internacional de referencia para esa fecha.")
            id_pd, precio_int = pd_row["ID_PRECIO_DIARIO"], pd_row["PRECIO_INTERNACIONAL_BS"]

        t0, t1 = fecha - timedelta(minutes=MINUTOS_SIMULTANEO), fecha + timedelta(minutes=MINUTOS_SIMULTANEO)
        a_simul = any(
            v["CI_COMPRADOR"] == ci and v["ID_DISPENSADOR"] != id_dispensador and t0 <= v["FECHA_HORA"] <= t1
            for v in self.db["VENTA"]
        )

        if q_subv > 0:
            res["tramos"].append({
                "TIPO_PRECIO": "SUBVENCIONADO", "CANTIDAD": round(q_subv, 3), "PRECIO_UNITARIO": float(precio_subv),
                "MONTO_TOTAL": round(q_subv * precio_subv + 1e-9, 2),
            })
        if q_int > 0:
            res["tramos"].append({
                "TIPO_PRECIO": "INTERNACIONAL", "CANTIDAD": round(q_int, 3), "PRECIO_UNITARIO": float(precio_int),
                "MONTO_TOTAL": round(q_int * precio_int + 1e-9, 2),
            })

        # Alertas (mismo orden y anclas que el paquete)
        if a_huella:
            alertas.append({"tipo": "SIN_HUELLA", "descripcion": "Huella no verificada: venta a precio internacional.", "ancla": "VENTA"})
        if a_comp:
            alertas.append({"tipo": "COMPRADOR_NO_PROPIETARIO", "descripcion": f"El comprador {ci} no es el propietario registrado ({dueno}) del vehiculo.", "ancla": "VENTA"})
        if a_prop:
            alertas.append({"tipo": "PROPIETARIO_NO_COINCIDE", "descripcion": f"VEHICULO.CI ({dueno}) distinto del propietario en RUAT ({ci_ruat}).", "ancla": "PLACA"})
        if a_tope:
            alertas.append({"tipo": "BIDON_TOPE_EXCEDIDO", "descripcion": f"Se pidio {cantidad:g} en bidon; se rechazo el excedente de {rechazado:g}.", "ancla": "CI"})
        if a_simul:
            alertas.append({"tipo": "COMPRAS_SIMULTANEAS", "descripcion": f"Compras de la misma persona en otro dispensador dentro de {MINUTOS_SIMULTANEO} minutos.", "ancla": "CI"})
        res["alertas"] = alertas

        texto = f"Subvencionado: {q_subv:g}; internacional: {q_int:g}"
        if rechazado > 0:
            res.update(estado="PARCIAL", mensaje=f"{texto}; rechazado por tope de bidon: {rechazado:g}")
        else:
            res.update(estado="OK", mensaje=texto)

        if not persistir:
            return res

        ids: list[int] = []
        for tr in res["tramos"]:
            subv = tr["TIPO_PRECIO"] == "SUBVENCIONADO"
            row = {
                "ID_VENTA": self.nid("VENTA", "ID_VENTA"), "ID_DISPENSADOR": id_dispensador, "PLACA_VEHICULO": placa,
                "ID_REGLA_CUPO": id_regla_cupo, "ID_REGLA_PRECIO": id_regla_precio if subv else None,
                "FECHA_HORA": fecha, "CANTIDAD": tr["CANTIDAD"], "TIPO_PRECIO": tr["TIPO_PRECIO"],
                "HUELLA_VERIFICADA": 1 if subv else huella_ok, "MONTO_TOTAL": tr["MONTO_TOTAL"],
                "PRECIO_UNITARIO": tr["PRECIO_UNITARIO"], "ID_PRECIO_DIARIO": None if subv else id_pd,
                "CI_COMPRADOR": ci, "ID_REGLA_BIDON": id_bidon, "ID_USUARIO": id_usuario,
            }
            self.db["VENTA"].append(row)
            ids.append(row["ID_VENTA"])
            nuevos = self._kv({
                "ID_VENTA": row["ID_VENTA"], "DISPENSADOR": id_dispensador, "PLACA": placa, "BIDON": id_bidon,
                "CI": ci, "CANTIDAD": row["CANTIDAD"], "TIPO": row["TIPO_PRECIO"], "PRECIO": row["PRECIO_UNITARIO"],
                "MONTO": row["MONTO_TOTAL"], "HUELLA": row["HUELLA_VERIFICADA"], "USUARIO": id_usuario,
            })
            self._auditar(ci, "INSERT", row["ID_VENTA"], "VENTA", fecha, nuevos=nuevos, detalle="VENTA", id_ref=row["ID_VENTA"])
        res["id_venta_1"] = ids[0] if ids else None
        res["id_venta_2"] = ids[1] if len(ids) > 1 else None
        self._insertar_alertas(alertas, fecha, ci, placa, res["id_venta_1"])
        return res

    def _insertar_alertas(self, alertas: list[dict], fecha: datetime, ci: str, placa: str | None, id_venta: int | None) -> None:
        for a in alertas:
            self.db["ALERTA"].append({
                "ID_ALERTA": self.nid("ALERTA", "ID_ALERTA"),
                "PLACA_VEHICULO": placa if a["ancla"] == "PLACA" else None,
                "ID_VENTA": id_venta if a["ancla"] == "VENTA" else None,
                "TIPO_ALERTA": a["tipo"], "DESCRIPCION": a["descripcion"][:400], "FECHA_HORA": fecha,
                "ESTADO": "PENDIENTE", "CI": ci if a["ancla"] == "CI" else None,
            })

    # ------------------------------------------------------------------
    # PKG_OPERACIONES.registrar_despacho
    # ------------------------------------------------------------------
    def _existencia_estimada(self, id_surtidor: int, id_comb: int, fecha: datetime) -> float:
        meds = [
            e for e in self.db["EXISTENCIA_SURTIDOR"]
            if e["ID_SURTIDOR"] == id_surtidor and e["ID_COMBUSTIBLE"] == id_comb and e["FECHA_ACTUALIZACION"] <= fecha
        ]
        if meds:
            m = max(meds, key=lambda e: e["FECHA_ACTUALIZACION"])
            med_c, med_f = m["CANTIDAD_DISPONIBLE"], m["FECHA_ACTUALIZACION"]
        else:
            med_c, med_f = 0.0, datetime(1900, 1, 1)
        despachado = sum(
            d["CANTIDAD"] for d in self.db["DESPACHO"]
            if d["ID_SURTIDOR"] == id_surtidor and d["ID_COMBUSTIBLE"] == id_comb and d["ESTADO"] == "REGISTRADO"
            and med_f < d["FECHA_HORA"] <= fecha
        )
        disp_ids = {
            d["ID_DISPENSADOR"] for d in self.db["DISPENSADOR"]
            if d["ID_SURTIDOR"] == id_surtidor and d["ID_COMBUSTIBLE"] == id_comb
        }
        vendido = sum(
            v["CANTIDAD"] for v in self.db["VENTA"] if v["ID_DISPENSADOR"] in disp_ids and med_f < v["FECHA_HORA"] <= fecha
        )
        return med_c + despachado - vendido

    def _procesar_despacho(
        self, id_usuario: int | None, id_planta: int, placa_cisterna: str | None, id_surtidor: int,
        id_combustible: int, cantidad: float, fecha: datetime | None,
    ) -> dict[str, Any]:
        if cantidad is None or cantidad <= 0:
            raise ApiError(20021, "La cantidad del despacho debe ser mayor que cero.")
        fecha = fecha or datetime.now()
        if not self.get("PLANTA_ALMACENAMIENTO", ID_PLANTA=id_planta):
            raise ApiError(20022, "La planta no existe.")
        comb = self.get("COMBUSTIBLE", ID_COMBUSTIBLE=id_combustible)
        if not comb:
            raise ApiError(20022, "El combustible no existe.")
        surt = self.get("SURTIDOR", ID_SURTIDOR=id_surtidor)
        if not surt:
            raise ApiError(20022, "El surtidor no existe.")
        if not self.where("DISPENSADOR", ID_SURTIDOR=id_surtidor, ID_COMBUSTIBLE=id_combustible):
            raise ApiError(20022, "El surtidor no tiene dispensador de ese combustible.")
        placa_cisterna = placa_cisterna or None
        if placa_cisterna is None:
            if comb["GRUPO"] == "LIQUIDO":
                raise ApiError(20023, "Un combustible LIQUIDO exige placa de cisterna.")
        elif not self.get("CISTERNA", PLACA_CISTERNA=placa_cisterna):
            raise ApiError(20024, "La cisterna no existe.")

        user = self.get("USUARIO_SISTEMA", ID_USUARIO=id_usuario) if id_usuario else None
        ci_aud = user["CI"] if user else None
        if comb["GRUPO"] == "LIQUIDO" and surt["CAPACIDAD_MAXIMA"] is not None:
            est = self._existencia_estimada(id_surtidor, id_combustible, fecha)
            if est + cantidad > surt["CAPACIDAD_MAXIMA"]:
                self._auditar(ci_aud, "RECHAZO_CAPACIDAD_SURTIDOR", f"SURTIDOR={id_surtidor};CANT={cantidad:g}", "DESPACHO", fecha)
                return {
                    "estado": "RECHAZADA", "id_despacho": None,
                    "mensaje": (f"Supera la capacidad del surtidor. Existencia estimada: {est:,.1f}, "
                                f"cantidad: {cantidad:,.1f}, capacidad: {surt['CAPACIDAD_MAXIMA']:,.1f}"),
                }
        row = {
            "ID_DESPACHO": self.nid("DESPACHO", "ID_DESPACHO"), "ID_PLANTA": id_planta, "PLACA_CISTERNA": placa_cisterna,
            "ID_SURTIDOR": id_surtidor, "ID_COMBUSTIBLE": id_combustible, "CANTIDAD": float(cantidad),
            "FECHA_HORA": fecha, "ESTADO": "REGISTRADO", "ID_USUARIO": id_usuario,
        }
        self.db["DESPACHO"].append(row)
        nuevos = self._kv({
            "ID_DESPACHO": row["ID_DESPACHO"], "PLANTA": id_planta, "CISTERNA": placa_cisterna, "SURTIDOR": id_surtidor,
            "COMBUSTIBLE": id_combustible, "CANTIDAD": row["CANTIDAD"], "ESTADO": "REGISTRADO", "USUARIO": id_usuario,
        })
        self._auditar(ci_aud, "INSERT", row["ID_DESPACHO"], "DESPACHO", fecha, nuevos=nuevos, detalle="DESPACHO", id_ref=row["ID_DESPACHO"])
        return {"estado": "OK", "mensaje": "Despacho registrado.", "id_despacho": row["ID_DESPACHO"]}

    # ------------------------------------------------------------------
    # PKG_API: operaciones con control de rol y alcance
    # ------------------------------------------------------------------
    def _exigir_operacion(self, u: dict[str, Any], operacion: str) -> None:
        if operacion not in OPERACIONES.get(u["ROL"], set()):
            raise ApiError(20101, f"Acceso denegado: el rol {u['ROL']} no puede ejecutar {operacion}.")

    def registrar_venta(
        self, id_usuario: int, id_dispensador: int, ci: str, placa: str | None, cantidad: float, huella_ok: int,
        fecha: datetime | None = None, solo_cotizar: bool = False,
    ) -> dict[str, Any]:
        u = self._usuario(id_usuario)
        self._exigir_operacion(u, "COTIZAR_VENTA" if solo_cotizar else "REGISTRAR_VENTA")
        disp = self.get("DISPENSADOR", ID_DISPENSADOR=id_dispensador)
        if disp:
            surt = self.get("SURTIDOR", ID_SURTIDOR=disp["ID_SURTIDOR"])
            if surt and surt["ID_ESTACION"] != u["ID_ESTACION"]:
                raise ApiError(20102, "El dispensador no pertenece a la estación del usuario.")
        return self._procesar_venta(id_usuario, id_dispensador, str(ci).strip(), placa, float(cantidad), int(huella_ok), fecha, not solo_cotizar)

    def registrar_despacho(
        self, id_usuario: int, id_planta: int, placa_cisterna: str | None, id_surtidor: int, id_combustible: int,
        cantidad: float, fecha: datetime | None = None,
    ) -> dict[str, Any]:
        u = self._usuario(id_usuario)
        self._exigir_operacion(u, "REGISTRAR_DESPACHO")
        if u["ID_PLANTA"] != id_planta:
            raise ApiError(20102, "La planta no corresponde a la asignada al usuario.")
        return self._procesar_despacho(id_usuario, id_planta, placa_cisterna, id_surtidor, id_combustible, float(cantidad), fecha)

    # ------------------------------------------------------------------
    # PKG_API.consultar_cupo
    # ------------------------------------------------------------------
    def consultar_cupo(self, id_usuario: int, termino: str, grupo: str = "LIQUIDO", hoy: date | None = None) -> dict[str, Any] | None:
        u = self._usuario(id_usuario)
        self._exigir_operacion(u, "CONSULTAR_CUPO")
        q = (termino or "").strip()
        if not q:
            return None
        ci = None
        veh = self.get("VEHICULO", PLACA_VEHICULO=q.upper())
        if veh:
            ci = veh["CI"]
        elif self.get("PERSONA", CI=q):
            ci = q
        else:
            ql = q.lower()
            m = next((p for p in self.db["PERSONA"] if ql in f"{p['NOMBRE']} {p['APELLIDO']}".lower()), None)
            ci = m["CI"] if m else None
        if ci is None:
            return None
        p = self.get("PERSONA", CI=ci)
        dia = hoy or date.today()
        grp = self._grupo_por_dispensador()
        cupo = self._cupo_persona(ci, grupo, dia, grp)
        comb = {c["ID_COMBUSTIBLE"]: c for c in self.db["COMBUSTIBLE"]}
        tv = {t["ID_TIPO_VEHICULO"]: t["NOMBRE"] for t in self.db["TIPO_VEHICULO"]}
        ts = {t["ID_TIPO_SERVICIO"]: t["NOMBRE"] for t in self.db["TIPO_SERVICIO"]}
        vrows = []
        for ve in self.where("VEHICULO", CI=ci):
            r = self.get("RUAT", PLACA_VEHICULO=ve["PLACA_VEHICULO"]) or {}
            vrows.append({
                "PLACA": ve["PLACA_VEHICULO"], "TIPO_VEHICULO": tv.get(ve["ID_TIPO_VEHICULO"]),
                "CAPACIDAD_TANQUE": r.get("CAPACIDAD_TANQUE"), "TIPO_SERVICIO": ts.get(r.get("ID_TIPO_SERVICIO")),
                "COMBUSTIBLE": comb[r["ID_COMBUSTIBLE"]]["TIPO"] if r else None, "ESTADO": ve["ESTADO"],
                "ES_REFERENCIA": ve["PLACA_VEHICULO"] == cupo["placa_referencia"],
            })
        rb = self._regla_vigente("REGLA_BIDON", dia)
        bidon = None
        if rb:
            b0 = inicio_bloque(rb["FECHA_INICIO"], rb["PERIODO_DIAS"], dia)
            b1 = b0 + timedelta(days=rb["PERIODO_DIAS"])
            usado = self._consumo_bidon(ci, b0, b1, False)
            usado_s = self._consumo_bidon(ci, b0, b1, True)
            bidon = {
                "tope": float(rb["CANTIDAD_TOPE"]), "restante": round(max(rb["CANTIDAD_TOPE"] - usado, 0), 3),
                "subvencionado_restante": round(max(rb["CANTIDAD_SUBVENCIONADA"] - usado_s, 0), 3) if rb["ESTADO_SUBVENCION"] == "ACTIVA" else 0.0,
                "bloque_desde": b0, "bloque_hasta": b1,
            }
        hist = [v for v in self.db["VENTA"] if v["CI_COMPRADOR"] == ci]
        dfh = pd.DataFrame(hist, columns=COLS["VENTA"]).sort_values("FECHA_HORA", ascending=False).head(60)
        if not dfh.empty:
            est_por_disp = self._estacion_por_dispensador()
            dfh["ESTACION"] = dfh["ID_DISPENSADOR"].map(est_por_disp)
        else:
            dfh["ESTACION"] = []
        persona = {k: p[k] for k in ("CI", "NOMBRE", "APELLIDO", "TELEFONO", "CORREO", "ESTADO")}
        return {"persona": persona, "vehiculos": pd.DataFrame(vrows), "cupo": cupo, "bidon": bidon, "historial": dfh}

    def _estacion_por_dispensador(self) -> dict[int, str]:
        est = {e["ID_ESTACION"]: e["NOMBRE"] for e in self.db["ESTACION_SERVICIO"]}
        surt = {s["ID_SURTIDOR"]: s["ID_ESTACION"] for s in self.db["SURTIDOR"]}
        return {d["ID_DISPENSADOR"]: est.get(surt.get(d["ID_SURTIDOR"])) for d in self.db["DISPENSADOR"]}

    # ------------------------------------------------------------------
    # PKG_API.listar: conjuntos de datos con alcance por rol
    # ------------------------------------------------------------------
    def listar(self, id_usuario: int, conjunto: str, filtros: dict[str, Any] | None = None) -> pd.DataFrame:
        u = self._usuario(id_usuario)
        if conjunto not in LECTURA.get(u["ROL"], set()):
            raise ApiError(20101, f"Acceso denegado: el rol {u['ROL']} no puede consultar {conjunto}.")
        fn = getattr(self, f"_ds_{conjunto.lower()}", None)
        if fn is None:
            raise ApiError(20103, f"Conjunto de datos desconocido: {conjunto}.")
        return fn(u, filtros or {})

    # --- catálogos ---------------------------------------------------
    def _ds_combustibles(self, u, f) -> pd.DataFrame:
        d = self.df("COMBUSTIBLE").rename(columns={"TIPO": "NOMBRE"})
        d["UNIDAD"] = d["GRUPO"].map(unidad_de_grupo)
        return d[["ID_COMBUSTIBLE", "NOMBRE", "GRUPO", "FAMILIA", "UNIDAD", "ESTADO"]]

    def _ds_tipos_vehiculo(self, u, f) -> pd.DataFrame:
        return self.df("TIPO_VEHICULO")

    def _ds_tipos_servicio(self, u, f) -> pd.DataFrame:
        return self.df("TIPO_SERVICIO")

    # --- infraestructura ----------------------------------------------
    def _ds_estaciones(self, u, f) -> pd.DataFrame:
        d = self.df("ESTACION_SERVICIO")
        if u["ROL"] in ("ADMIN_ESTACION", "CAJERO"):
            d = d[d["ID_ESTACION"] == u["ID_ESTACION"]]
        return d.reset_index(drop=True)

    def _familia_surtidor(self, id_surtidor: int) -> str | None:
        """Tipo del surtidor = familia de sus combustibles (existencias + dispensadores): una = ese tipo; varias = MIXTO; ninguna = None."""
        fam = {c["ID_COMBUSTIBLE"]: c["FAMILIA"] for c in self.db["COMBUSTIBLE"]}
        ids = {e["ID_COMBUSTIBLE"] for e in self.db["EXISTENCIA_SURTIDOR"] if e["ID_SURTIDOR"] == id_surtidor}
        ids |= {d["ID_COMBUSTIBLE"] for d in self.db["DISPENSADOR"] if d["ID_SURTIDOR"] == id_surtidor}
        familias = {fam[i] for i in ids if i in fam}
        if not familias:
            return None
        return next(iter(familias)) if len(familias) == 1 else "MIXTO"

    def _exigir_familia(self, id_surtidor: int, id_comb: int) -> None:
        tipo = self._familia_surtidor(id_surtidor)
        if tipo in (None, "MIXTO"):
            return
        fam = self.get("COMBUSTIBLE", ID_COMBUSTIBLE=id_comb)["FAMILIA"]
        if fam != tipo:
            raise ApiError(20125, f"El surtidor es de tipo {tipo}: solo admite combustibles de esa familia (el elegido es {fam}).")

    def _ds_surtidores(self, u, f) -> pd.DataFrame:
        d = self.df("SURTIDOR")
        if u["ROL"] in ("ADMIN_ESTACION", "CAJERO"):
            d = d[d["ID_ESTACION"] == u["ID_ESTACION"]]
        est = self.df("ESTACION_SERVICIO")[["ID_ESTACION", "NOMBRE", "DEPARTAMENTO"]].rename(columns={"NOMBRE": "ESTACION"})
        d = d.merge(est, on="ID_ESTACION", how="left")
        d["CODIGO"] = d["ID_SURTIDOR"].map(self._codigo_surtidor)
        d["TIPO"] = d["ID_SURTIDOR"].map(self._familia_surtidor)
        d["UNIDAD"] = d["TIPO"].map(lambda t: "m3" if t == "GNV" else "L")
        return d[["ID_SURTIDOR", "CODIGO", "ID_ESTACION", "ESTACION", "DEPARTAMENTO", "CAPACIDAD_MAXIMA", "ESTADO", "TIPO", "UNIDAD"]].reset_index(drop=True)

    def _ds_dispensadores(self, u, f) -> pd.DataFrame:
        s = self._ds_surtidores(u, f)[["ID_SURTIDOR", "CODIGO", "ID_ESTACION", "ESTACION"]].rename(columns={"CODIGO": "SURTIDOR"})
        c = self._ds_combustibles(u, f)[["ID_COMBUSTIBLE", "NOMBRE", "GRUPO", "UNIDAD"]].rename(columns={"NOMBRE": "COMBUSTIBLE"})
        d = self.df("DISPENSADOR").merge(s, on="ID_SURTIDOR", how="inner").merge(c, on="ID_COMBUSTIBLE", how="left")
        d["DISPENSADOR_LABEL"] = d["SURTIDOR"] + " · " + d["NUMERO_MANGUERA"].astype(str) + " · " + d["COMBUSTIBLE"]
        return d[[
            "ID_DISPENSADOR", "ID_SURTIDOR", "SURTIDOR", "ID_ESTACION", "ESTACION", "ID_COMBUSTIBLE", "COMBUSTIBLE",
            "GRUPO", "UNIDAD", "NUMERO_MANGUERA", "DISPENSADOR_LABEL", "ESTADO",
        ]].reset_index(drop=True)

    def _ds_plantas(self, u, f) -> pd.DataFrame:
        d = self.df("PLANTA_ALMACENAMIENTO")
        if u["ROL"] == "RESP_DESPACHO":
            d = d[d["ID_PLANTA"] == u["ID_PLANTA"]]
        return d.reset_index(drop=True)

    def _ds_empresas(self, u, f) -> pd.DataFrame:
        return self.df("EMPRESA_TRANSPORTE")

    def _ds_conductores(self, u, f) -> pd.DataFrame:
        p = self.df("PERSONA")
        p["NOMBRE_COMPLETO"] = p["NOMBRE"] + " " + p["APELLIDO"]
        d = self.df("CONDUCTOR").merge(p[["CI", "NOMBRE_COMPLETO"]], on="CI", how="left").rename(columns={"NOMBRE_COMPLETO": "NOMBRE"})
        return d[["ID_CONDUCTOR", "LICENCIA", "CI", "NOMBRE", "ESTADO"]]

    def _ds_cisternas(self, u, f) -> pd.DataFrame:
        emp = self.df("EMPRESA_TRANSPORTE")[["ID_EMPRESA", "NOMBRE"]].rename(columns={"NOMBRE": "EMPRESA"})
        con = self._ds_conductores(u, f)[["ID_CONDUCTOR", "NOMBRE", "LICENCIA"]].rename(columns={"NOMBRE": "CONDUCTOR"})
        d = self.df("CISTERNA").merge(emp, on="ID_EMPRESA", how="left").merge(con, on="ID_CONDUCTOR", how="left")
        return d[["PLACA_CISTERNA", "ID_EMPRESA", "EMPRESA", "ID_CONDUCTOR", "CONDUCTOR", "LICENCIA", "CAPACIDAD_COMBUSTIBLE", "UNIDAD_MEDIDA", "ESTADO"]]

    # --- personas / vehículos ------------------------------------------
    def _ds_personas(self, u, f) -> pd.DataFrame:
        d = self.df("PERSONA")
        d["TIENE_HUELLA"] = d["HUELLA_DIGITAL"].notna()
        return d[["CI", "NOMBRE", "APELLIDO", "TELEFONO", "CORREO", "DIRECCION", "ESTADO", "TIENE_HUELLA"]]

    def _ds_ruat(self, u, f) -> pd.DataFrame:
        ts = self.df("TIPO_SERVICIO")[["ID_TIPO_SERVICIO", "NOMBRE"]].rename(columns={"NOMBRE": "TIPO_SERVICIO"})
        cb = self.df("COMBUSTIBLE")[["ID_COMBUSTIBLE", "TIPO"]].rename(columns={"TIPO": "COMBUSTIBLE"})
        pe = self.df("PERSONA")
        pe["PROPIETARIO"] = pe["NOMBRE"] + " " + pe["APELLIDO"]
        d = (self.df("RUAT").merge(ts, on="ID_TIPO_SERVICIO", how="left").merge(cb, on="ID_COMBUSTIBLE", how="left")
             .merge(pe[["CI", "PROPIETARIO"]], left_on="CI_PROPIETARIO", right_on="CI", how="left"))
        return d[[
            "ID_RUAT", "PLACA_VEHICULO", "MARCA", "MODELO", "ANIO", "COLOR", "CAPACIDAD_TANQUE", "CILINDRADA", "ID_TIPO_SERVICIO",
            "TIPO_SERVICIO", "ID_COMBUSTIBLE", "COMBUSTIBLE", "CI_PROPIETARIO", "PROPIETARIO", "FECHA_REGISTRO", "ESTADO_REGISTRO",
        ]]

    def _ds_vehiculos(self, u, f) -> pd.DataFrame:
        tv = self.df("TIPO_VEHICULO")[["ID_TIPO_VEHICULO", "NOMBRE"]].rename(columns={"NOMBRE": "TIPO_VEHICULO"})
        pe = self.df("PERSONA")
        pe["PROPIETARIO"] = pe["NOMBRE"] + " " + pe["APELLIDO"]
        d = self.df("VEHICULO").merge(tv, on="ID_TIPO_VEHICULO", how="left").merge(pe[["CI", "PROPIETARIO"]], on="CI", how="left")
        ru = self._ds_ruat(u, f)[["PLACA_VEHICULO", "MARCA", "MODELO", "CAPACIDAD_TANQUE", "CI_PROPIETARIO"]]
        d = d.merge(ru, on="PLACA_VEHICULO", how="left")
        return d[[
            "PLACA_VEHICULO", "CI", "PROPIETARIO", "ID_TIPO_VEHICULO", "TIPO_VEHICULO", "ESTADO", "MARCA", "MODELO",
            "CAPACIDAD_TANQUE", "CI_PROPIETARIO",
        ]]

    def _ds_usuarios(self, u, f) -> pd.DataFrame:
        d = self.df("USUARIO_SISTEMA")
        pe = self.df("PERSONA")
        pe["NOMBRE_COMPLETO"] = pe["NOMBRE"] + " " + pe["APELLIDO"]
        d = d.merge(pe[["CI", "NOMBRE_COMPLETO"]], on="CI", how="left")
        est = {e["ID_ESTACION"]: e["NOMBRE"] for e in self.db["ESTACION_SERVICIO"]}
        pla = {p["ID_PLANTA"]: p["NOMBRE"] for p in self.db["PLANTA_ALMACENAMIENTO"]}

        def asign(r: pd.Series) -> str:
            if pd.notna(r["ID_ESTACION"]):
                return est.get(int(r["ID_ESTACION"]), "—")
            if pd.notna(r["ID_PLANTA"]):
                return pla.get(int(r["ID_PLANTA"]), "—")
            return "Nacional (ANH)"

        d["ASIGNACION"] = d.apply(asign, axis=1) if not d.empty else []
        return d[[
            "ID_USUARIO", "NOMBRE_USUARIO", "CI", "NOMBRE_COMPLETO", "ROL", "ESTADO", "INTENTOS_FALLIDOS",
            "FECHA_ULTIMO_ACCESO", "ID_ESTACION", "ID_PLANTA", "ASIGNACION",
        ]]

    # --- reglas y precios ------------------------------------------------
    @staticmethod
    def _estado_vigencia(fecha_fin: Any, hoy: date) -> str:
        return "ACTIVO" if (fecha_fin is None or pd.isna(fecha_fin) or fecha_fin >= hoy) else "CERRADA"

    def _ds_reglas_cupo(self, u, f) -> pd.DataFrame:
        tv = self.df("TIPO_VEHICULO")[["ID_TIPO_VEHICULO", "NOMBRE"]].rename(columns={"NOMBRE": "TIPO_VEHICULO"})
        ts = self.df("TIPO_SERVICIO")[["ID_TIPO_SERVICIO", "NOMBRE"]].rename(columns={"NOMBRE": "TIPO_SERVICIO"})
        rg = self.df("REGLA")[["ID_REGLA", "NOMBRE"]].rename(columns={"NOMBRE": "NOMBRE_REGLA"})
        d = self.df("REGLA_CUPO").merge(tv, on="ID_TIPO_VEHICULO", how="left").merge(ts, on="ID_TIPO_SERVICIO", how="left").merge(rg, on="ID_REGLA", how="left")
        hoy = date.today()
        d["ESTADO"] = d["FECHA_FIN"].map(lambda x: self._estado_vigencia(x, hoy))
        return d.sort_values("ID_REGLA_CUPO").reset_index(drop=True)

    def _ds_reglas_precio(self, u, f) -> pd.DataFrame:
        cb = self.df("COMBUSTIBLE")[["ID_COMBUSTIBLE", "TIPO"]].rename(columns={"TIPO": "COMBUSTIBLE"})
        rg = self.df("REGLA")[["ID_REGLA", "NOMBRE"]].rename(columns={"NOMBRE": "NOMBRE_REGLA"})
        d = self.df("REGLA_PRECIO").merge(cb, on="ID_COMBUSTIBLE", how="left").merge(rg, on="ID_REGLA", how="left")
        hoy = date.today()
        d["ESTADO"] = d["FECHA_FIN"].map(lambda x: self._estado_vigencia(x, hoy))
        return d.sort_values("ID_REGLA_PRECIO").reset_index(drop=True)

    def _ds_reglas_bidon(self, u, f) -> pd.DataFrame:
        rg = self.df("REGLA")[["ID_REGLA", "NOMBRE"]].rename(columns={"NOMBRE": "NOMBRE_REGLA"})
        d = self.df("REGLA_BIDON").merge(rg, on="ID_REGLA", how="left")
        hoy = date.today()
        d["ESTADO"] = d["FECHA_FIN"].map(lambda x: self._estado_vigencia(x, hoy))
        return d.sort_values("ID_REGLA_BIDON").reset_index(drop=True)

    def _ds_precios_diarios(self, u, f) -> pd.DataFrame:
        cb = self.df("COMBUSTIBLE")[["ID_COMBUSTIBLE", "TIPO"]].rename(columns={"TIPO": "COMBUSTIBLE"})
        d = self.df("PRECIO_DIARIO_REFERENCIA").merge(cb, on="ID_COMBUSTIBLE", how="left")
        return d.sort_values(["FECHA", "ID_COMBUSTIBLE"], ascending=[False, True]).reset_index(drop=True)

    # --- existencias -------------------------------------------------------
    def _ds_existencias_surtidor(self, u, f) -> pd.DataFrame:
        surt = self._ds_surtidores(u, f)
        permitidos = set(surt["ID_SURTIDOR"])
        info = surt.set_index("ID_SURTIDOR")
        comb = self._ds_combustibles(u, f).set_index("ID_COMBUSTIBLE")
        ahora = datetime.now() + timedelta(seconds=1)
        ultimas: dict[tuple[int, int], dict] = {}
        for e in self.db["EXISTENCIA_SURTIDOR"]:
            k = (e["ID_SURTIDOR"], e["ID_COMBUSTIBLE"])
            if e["ID_SURTIDOR"] in permitidos and (k not in ultimas or e["FECHA_ACTUALIZACION"] > ultimas[k]["FECHA_ACTUALIZACION"]):
                ultimas[k] = e
        out = []
        for (ids, idc), e in ultimas.items():
            est = max(self._existencia_estimada(ids, idc, ahora), 0.0)
            cap = info.loc[ids, "CAPACIDAD_MAXIMA"]
            pct = None if pd.isna(cap) else round(min(max(est / cap * 100.0, 0.0), 100.0), 1)
            out.append({
                "ID_EXISTENCIA": e["ID_EXISTENCIA"], "ID_SURTIDOR": ids, "SURTIDOR": info.loc[ids, "CODIGO"],
                "ID_ESTACION": info.loc[ids, "ID_ESTACION"], "ESTACION": info.loc[ids, "ESTACION"], "ID_COMBUSTIBLE": idc,
                "COMBUSTIBLE": comb.loc[idc, "NOMBRE"], "UNIDAD": comb.loc[idc, "UNIDAD"],
                "CANTIDAD_MEDIDA": e["CANTIDAD_DISPONIBLE"], "CANTIDAD_DISPONIBLE": round(est, 2),
                "FECHA_ACTUALIZACION": e["FECHA_ACTUALIZACION"], "CAPACIDAD_MAXIMA": cap, "PORCENTAJE": pct,
            })
        cols = [
            "ID_EXISTENCIA", "ID_SURTIDOR", "SURTIDOR", "ID_ESTACION", "ESTACION", "ID_COMBUSTIBLE", "COMBUSTIBLE", "UNIDAD",
            "CANTIDAD_MEDIDA", "CANTIDAD_DISPONIBLE", "FECHA_ACTUALIZACION", "CAPACIDAD_MAXIMA", "PORCENTAJE",
        ]
        return pd.DataFrame(out, columns=cols).sort_values(["ESTACION", "SURTIDOR", "COMBUSTIBLE"]).reset_index(drop=True)

    def _ds_existencias_planta(self, u, f) -> pd.DataFrame:
        pl = self._ds_plantas(u, f)[["ID_PLANTA", "NOMBRE", "CAPACIDAD_MAXIMA"]].rename(columns={"NOMBRE": "PLANTA", "CAPACIDAD_MAXIMA": "CAPACIDAD_MAXIMA_PLANTA"})
        cb = self._ds_combustibles(u, f)[["ID_COMBUSTIBLE", "NOMBRE", "UNIDAD"]].rename(columns={"NOMBRE": "COMBUSTIBLE"})
        d = self.df("EXISTENCIA_PLANTA").merge(pl, on="ID_PLANTA", how="inner").merge(cb, on="ID_COMBUSTIBLE", how="left")
        if not d.empty:
            d = d.sort_values("FECHA_ACTUALIZACION").groupby(["ID_PLANTA", "ID_COMBUSTIBLE"], as_index=False).last()
        d["PORCENTAJE"] = (d["CANTIDAD_DISPONIBLE"] / d["CAPACIDAD_MAXIMA_PLANTA"] * 100.0).clip(0, 100).round(1) if not d.empty else []
        return d[[
            "ID_EXISTENCIA_PLANTA", "ID_PLANTA", "PLANTA", "ID_COMBUSTIBLE", "COMBUSTIBLE", "UNIDAD", "CANTIDAD_DISPONIBLE",
            "FECHA_ACTUALIZACION", "CAPACIDAD_MAXIMA_PLANTA", "PORCENTAJE",
        ]].reset_index(drop=True)

    # --- movimientos ---------------------------------------------------------
    def _ds_ventas(self, u, f) -> pd.DataFrame:
        v = self.df("VENTA")
        rol = u["ROL"]
        if rol == "CAJERO":
            v = v[v["ID_USUARIO"] == u["ID_USUARIO"]]
        disp = self._ds_dispensadores({"ROL": "SUPERVISOR_ANH"}, {})
        if rol == "ADMIN_ESTACION":
            v = v.merge(disp[["ID_DISPENSADOR", "ID_ESTACION"]], on="ID_DISPENSADOR", how="left")
            v = v[v["ID_ESTACION"] == u["ID_ESTACION"]].drop(columns=["ID_ESTACION"])
        est = self.df("ESTACION_SERVICIO")[["ID_ESTACION", "CIUDAD", "DEPARTAMENTO"]]
        disp = disp.merge(est, on="ID_ESTACION", how="left")
        d = v.merge(
            disp[["ID_DISPENSADOR", "ID_ESTACION", "ESTACION", "CIUDAD", "DEPARTAMENTO", "ID_SURTIDOR", "SURTIDOR", "NUMERO_MANGUERA",
                  "DISPENSADOR_LABEL", "ID_COMBUSTIBLE", "COMBUSTIBLE", "GRUPO", "UNIDAD"]],
            on="ID_DISPENSADOR", how="left",
        )
        ru = self.df("RUAT")[["PLACA_VEHICULO", "ID_TIPO_SERVICIO", "CAPACIDAD_TANQUE"]]
        ts = self.df("TIPO_SERVICIO")[["ID_TIPO_SERVICIO", "NOMBRE"]].rename(columns={"NOMBRE": "TIPO_SERVICIO"})
        ve = self.df("VEHICULO")[["PLACA_VEHICULO", "ID_TIPO_VEHICULO"]]
        tv = self.df("TIPO_VEHICULO")[["ID_TIPO_VEHICULO", "NOMBRE"]].rename(columns={"NOMBRE": "TIPO_VEHICULO"})
        d = (d.merge(ru, on="PLACA_VEHICULO", how="left").merge(ts, on="ID_TIPO_SERVICIO", how="left")
             .merge(ve, on="PLACA_VEHICULO", how="left").merge(tv, on="ID_TIPO_VEHICULO", how="left"))
        us = self.df("USUARIO_SISTEMA")[["ID_USUARIO", "NOMBRE_USUARIO"]].rename(columns={"NOMBRE_USUARIO": "USUARIO"})
        d = d.merge(us, on="ID_USUARIO", how="left")
        d["ES_BIDON"] = d["ID_REGLA_BIDON"].notna()
        # Venta en bidón: no hay vehículo, así que tipo de vehículo y de servicio quedan vacíos (NULL).
        # La modalidad se identifica con ES_BIDON / ID_REGLA_BIDON, nunca con un texto "BIDON" en esas columnas.
        d["TIPO_SERVICIO"] = d["TIPO_SERVICIO"].where(~d["ES_BIDON"], None)
        d["TIPO_VEHICULO"] = d["TIPO_VEHICULO"].where(~d["ES_BIDON"], None)
        d = d.rename(columns={"PLACA_VEHICULO": "PLACA"})
        if rol == "ADMIN_ESTACION":
            d["CI_COMPRADOR"] = d["CI_COMPRADOR"].map(mask_ci)
        cols = [
            "ID_VENTA", "FECHA_HORA", "ID_USUARIO", "USUARIO", "ID_ESTACION", "ESTACION", "CIUDAD", "DEPARTAMENTO", "ID_SURTIDOR",
            "SURTIDOR", "ID_DISPENSADOR", "NUMERO_MANGUERA", "DISPENSADOR_LABEL", "ID_COMBUSTIBLE", "COMBUSTIBLE", "GRUPO", "UNIDAD",
            "PLACA", "TIPO_VEHICULO", "TIPO_SERVICIO", "CAPACIDAD_TANQUE", "CI_COMPRADOR", "CANTIDAD", "PRECIO_UNITARIO",
            "MONTO_TOTAL", "TIPO_PRECIO", "HUELLA_VERIFICADA", "ES_BIDON", "ID_REGLA_CUPO", "ID_REGLA_PRECIO", "ID_REGLA_BIDON",
        ]
        d = d[cols].sort_values("FECHA_HORA", ascending=False).reset_index(drop=True)
        desde, hasta = f.get("desde"), f.get("hasta")
        if desde is not None:
            d = d[d["FECHA_HORA"] >= _ts(desde)]
        if hasta is not None:
            d = d[d["FECHA_HORA"] < _ts(hasta) + timedelta(days=1)]
        return d.reset_index(drop=True)

    def _ds_alertas(self, u, f) -> pd.DataFrame:
        ventas_all = self._ds_ventas({"ROL": "SUPERVISOR_ANH", "ID_USUARIO": None}, {})
        vmap = ventas_all.drop_duplicates("ID_VENTA").set_index("ID_VENTA")
        est_por_ci: dict[str, list[tuple[datetime, int]]] = {}
        est_por_placa: dict[str, list[tuple[datetime, int]]] = {}
        for _, r in ventas_all.iterrows():
            est_por_ci.setdefault(r["CI_COMPRADOR"], []).append((r["FECHA_HORA"], r["ID_ESTACION"]))
            if isinstance(r["PLACA"], str):
                est_por_placa.setdefault(r["PLACA"], []).append((r["FECHA_HORA"], r["ID_ESTACION"]))

        def estacion_de(a: dict) -> int | None:
            if a["ID_VENTA"] is not None and a["ID_VENTA"] in vmap.index:
                return int(vmap.loc[a["ID_VENTA"], "ID_ESTACION"])
            cand = est_por_placa.get(a["PLACA_VEHICULO"], []) if a["PLACA_VEHICULO"] else est_por_ci.get(a["CI"], [])
            previos = [x for x in cand if x[0] <= a["FECHA_HORA"]]
            return int(max(previos)[1]) if previos else None

        est_nom = {e["ID_ESTACION"]: (e["NOMBRE"], e["DEPARTAMENTO"]) for e in self.db["ESTACION_SERVICIO"]}
        out = []
        for a in self.db["ALERTA"]:
            ide = estacion_de(a)
            placa = a["PLACA_VEHICULO"]
            ci = a["CI"]
            if a["ID_VENTA"] is not None and a["ID_VENTA"] in vmap.index:
                vr = vmap.loc[a["ID_VENTA"]]
                placa = vr["PLACA"] if isinstance(vr["PLACA"], str) else None
                ci = vr["CI_COMPRADOR"]
            out.append({
                "ID_ALERTA": a["ID_ALERTA"], "FECHA_HORA": a["FECHA_HORA"], "TIPO_ALERTA": a["TIPO_ALERTA"],
                "DESCRIPCION": a["DESCRIPCION"], "ESTADO": a["ESTADO"], "PLACA": placa, "ID_VENTA": a["ID_VENTA"],
                "CI": ci, "ID_ESTACION": ide, "ESTACION": est_nom[ide][0] if ide else None,
                "DEPARTAMENTO": est_nom[ide][1] if ide else None,
                "ANCLA": "VENTA" if a["ID_VENTA"] is not None else ("PLACA" if a["PLACA_VEHICULO"] else "CI"),
            })
        cols = ["ID_ALERTA", "FECHA_HORA", "TIPO_ALERTA", "DESCRIPCION", "ESTADO", "PLACA", "ID_VENTA", "CI", "ID_ESTACION", "ESTACION", "DEPARTAMENTO", "ANCLA"]
        d = pd.DataFrame(out, columns=cols)
        if u["ROL"] == "ADMIN_ESTACION":
            d = d[d["ID_ESTACION"] == u["ID_ESTACION"]]
            d["CI"] = d["CI"].map(mask_ci)
        return d.sort_values("FECHA_HORA", ascending=False).reset_index(drop=True)

    def _ds_despachos(self, u, f) -> pd.DataFrame:
        d = self.df("DESPACHO")
        if u["ROL"] == "RESP_DESPACHO":
            d = d[d["ID_USUARIO"] == u["ID_USUARIO"]]
        pl = self.df("PLANTA_ALMACENAMIENTO")[["ID_PLANTA", "NOMBRE"]].rename(columns={"NOMBRE": "PLANTA"})
        sur = self._ds_surtidores({"ROL": "SUPERVISOR_ANH"}, {})[["ID_SURTIDOR", "CODIGO", "ID_ESTACION", "ESTACION"]].rename(columns={"CODIGO": "SURTIDOR"})
        cb = self._ds_combustibles(u, f)[["ID_COMBUSTIBLE", "NOMBRE", "UNIDAD"]].rename(columns={"NOMBRE": "COMBUSTIBLE"})
        cis = self._ds_cisternas(u, f)[["PLACA_CISTERNA", "CONDUCTOR", "LICENCIA"]]
        us = self.df("USUARIO_SISTEMA")[["ID_USUARIO", "NOMBRE_USUARIO"]].rename(columns={"NOMBRE_USUARIO": "USUARIO"})
        d = (d.merge(pl, on="ID_PLANTA", how="left").merge(sur, on="ID_SURTIDOR", how="left").merge(cb, on="ID_COMBUSTIBLE", how="left")
             .merge(cis, on="PLACA_CISTERNA", how="left").merge(us, on="ID_USUARIO", how="left"))
        d["CISTERNA_PLACA"] = d["PLACA_CISTERNA"].fillna("DUCTO")
        d["SURTIDOR_DESTINO"] = d["ESTACION"].fillna("") + " (" + d["SURTIDOR"].fillna("") + ")"
        cols = [
            "ID_DESPACHO", "FECHA_HORA", "ID_PLANTA", "PLANTA", "PLACA_CISTERNA", "CISTERNA_PLACA", "CONDUCTOR", "LICENCIA",
            "ID_SURTIDOR", "SURTIDOR", "ID_ESTACION", "ESTACION", "SURTIDOR_DESTINO", "ID_COMBUSTIBLE", "COMBUSTIBLE", "UNIDAD",
            "CANTIDAD", "ESTADO", "ID_USUARIO", "USUARIO",
        ]
        d = d[cols].sort_values("FECHA_HORA", ascending=False).reset_index(drop=True)
        desde, hasta = f.get("desde"), f.get("hasta")
        if desde is not None:
            d = d[d["FECHA_HORA"] >= _ts(desde)]
        if hasta is not None:
            d = d[d["FECHA_HORA"] < _ts(hasta) + timedelta(days=1)]
        return d.reset_index(drop=True)

    def _ds_auditoria(self, u, f) -> pd.DataFrame:
        d = self.df("AUDITORIA_GENERAL")
        pe = self.df("PERSONA")
        pe["NOMBRE_PERSONA"] = pe["NOMBRE"] + " " + pe["APELLIDO"]
        d = d.merge(pe[["CI", "NOMBRE_PERSONA"]], on="CI", how="left")
        return d.sort_values("FECHA_HORA", ascending=False).reset_index(drop=True)

    def _ds_auditoria_detalle(self, u, f) -> pd.DataFrame:
        id_aud = f.get("id_auditoria")
        modulo = f.get("modulo")
        tabla = {"VENTA": "AUDITORIA_VENTA", "DESPACHO": "AUDITORIA_DESPACHO", "REGLA": "AUDITORIA_REGLA"}.get(modulo)
        if not tabla:
            return pd.DataFrame(columns=["ID_AUDITORIA", "DATOS_NUEVOS", "DATOS_ANTERIORES"])
        d = self.df(tabla)
        d = d[d["ID_AUDITORIA"] == id_aud]
        return d[["ID_AUDITORIA", "DATOS_NUEVOS", "DATOS_ANTERIORES"]].reset_index(drop=True)

    # ------------------------------------------------------------------
    # PKG_API.guardar: altas y cambios con validación, alcance y auditoría
    # ------------------------------------------------------------------
    def guardar(self, id_usuario: int, entidad: str, accion: str, datos: dict[str, Any], clave: Any = None) -> tuple[bool, str]:
        u = self._usuario(id_usuario)
        if entidad not in ESCRITURA.get(u["ROL"], set()):
            return False, f"Acceso denegado: el rol {u['ROL']} no puede modificar {entidad}."
        try:
            msg = self._guardar(u, entidad, accion, dict(datos or {}), clave)
            return True, msg
        except ApiError as exc:
            return False, exc.mensaje

    # configuración por entidad: tabla, PK, columnas editables, obligatorias, tiene ESTADO
    _ENT: dict[str, dict[str, Any]] = {
        "PERSONA": dict(tabla="PERSONA", pk="CI", campos=["CI", "NOMBRE", "APELLIDO", "TELEFONO", "CORREO", "DIRECCION"], req=["CI", "NOMBRE", "APELLIDO"], estado=True, auto=False),
        "VEHICULO": dict(tabla="VEHICULO", pk="PLACA_VEHICULO", campos=["PLACA_VEHICULO", "CI", "ID_TIPO_VEHICULO"], req=["PLACA_VEHICULO", "CI", "ID_TIPO_VEHICULO"], estado=True, auto=False),
        "RUAT": dict(tabla="RUAT", pk="ID_RUAT", campos=["PLACA_VEHICULO", "MARCA", "MODELO", "ANIO", "COLOR", "CAPACIDAD_TANQUE", "ID_TIPO_SERVICIO", "CI_PROPIETARIO", "ID_COMBUSTIBLE", "CILINDRADA"], req=["PLACA_VEHICULO", "MARCA", "MODELO", "CAPACIDAD_TANQUE", "ID_TIPO_SERVICIO", "CI_PROPIETARIO", "ID_COMBUSTIBLE"], estado=False, auto=True),
        "USUARIO": dict(tabla="USUARIO_SISTEMA", pk="ID_USUARIO", campos=["CI", "NOMBRE_USUARIO", "ROL", "ID_ESTACION", "ID_PLANTA"], req=["CI", "NOMBRE_USUARIO", "ROL"], estado=True, auto=True),
        "ESTACION": dict(tabla="ESTACION_SERVICIO", pk="ID_ESTACION", campos=["NOMBRE", "DIRECCION", "CIUDAD", "DEPARTAMENTO", "LATITUD", "LONGITUD"], req=["NOMBRE", "DIRECCION"], estado=True, auto=True),
        "SURTIDOR": dict(tabla="SURTIDOR", pk="ID_SURTIDOR", campos=["ID_ESTACION", "CAPACIDAD_MAXIMA"], req=["ID_ESTACION"], estado=True, auto=True),
        "DISPENSADOR": dict(tabla="DISPENSADOR", pk="ID_DISPENSADOR", campos=["ID_SURTIDOR", "ID_COMBUSTIBLE", "NUMERO_MANGUERA"], req=["ID_SURTIDOR", "ID_COMBUSTIBLE", "NUMERO_MANGUERA"], estado=True, auto=True),
        "PLANTA": dict(tabla="PLANTA_ALMACENAMIENTO", pk="ID_PLANTA", campos=["NOMBRE", "UBICACION", "CAPACIDAD_MAXIMA"], req=["NOMBRE", "UBICACION", "CAPACIDAD_MAXIMA"], estado=False, auto=True),
        "EMPRESA": dict(tabla="EMPRESA_TRANSPORTE", pk="ID_EMPRESA", campos=["NOMBRE", "NIT", "TELEFONO", "DIRECCION"], req=["NOMBRE", "NIT"], estado=True, auto=True),
        "CONDUCTOR": dict(tabla="CONDUCTOR", pk="ID_CONDUCTOR", campos=["LICENCIA", "CI"], req=["LICENCIA", "CI"], estado=True, auto=True),
        "CISTERNA": dict(tabla="CISTERNA", pk="PLACA_CISTERNA", campos=["PLACA_CISTERNA", "ID_EMPRESA", "ID_CONDUCTOR", "CAPACIDAD_COMBUSTIBLE", "UNIDAD_MEDIDA"], req=["PLACA_CISTERNA", "ID_EMPRESA", "ID_CONDUCTOR", "CAPACIDAD_COMBUSTIBLE", "UNIDAD_MEDIDA"], estado=True, auto=False),
        "ALERTA": dict(tabla="ALERTA", pk="ID_ALERTA", campos=[], req=[], estado=True, auto=True),
    }

    def _guardar(self, u: dict, entidad: str, accion: str, d: dict[str, Any], clave: Any) -> str:
        ahora = datetime.now()
        # --- entidades especiales -------------------------------------------------
        if entidad in ("REGLA_CUPO", "REGLA_PRECIO", "REGLA_BIDON"):
            return self._guardar_regla(u, entidad, accion, d, clave, ahora)
        if entidad == "PRECIO_DIARIO":
            return self._guardar_precio_diario(u, d, ahora)
        if entidad == "EXISTENCIA_SURTIDOR":
            return self._guardar_existencia_surtidor(u, d, ahora)
        if entidad == "EXISTENCIA_PLANTA":
            return self._guardar_existencia_planta(u, d, ahora)

        cfg = self._ENT[entidad]
        tabla, pk = cfg["tabla"], cfg["pk"]
        self._validar_alcance(u, entidad, accion, d, clave)

        if entidad == "ALERTA" and u["ROL"] != "SUPERVISOR_ANH":
            raise ApiError(20101, "Solo el Supervisor ANH puede cambiar el estado de las alertas.")

        if accion == "ELIMINAR":
            return self._eliminar(u, entidad, clave, ahora)

        if accion == "CAMBIAR_ESTADO_LOTE":
            return self._cambiar_estado_lote(u, entidad, d, clave, ahora)

        if accion == "EDITAR":
            # Contrato: SURTIDOR solo cambia CAPACIDAD_MAXIMA; DISPENSADOR solo ID_COMBUSTIBLE y NUMERO_MANGUERA.
            editables = {"SURTIDOR": ["CAPACIDAD_MAXIMA"], "DISPENSADOR": ["ID_COMBUSTIBLE", "NUMERO_MANGUERA"]}.get(entidad)
            if editables is None:
                raise ApiError(20113, f"Acción no permitida para {entidad}: EDITAR.")
            if clave is None or not self.get(tabla, **{pk: clave}):
                raise ApiError(20110, f"No existe {entidad} con clave {clave}.")
            d = {k: v for k, v in d.items() if k in editables}
            if not d:
                raise ApiError(20112, f"No hay datos para editar. Campos permitidos: {', '.join(editables)}.")
            accion = "ACTUALIZAR"

        if accion == "CAMBIAR_ESTADO":
            fila = self.get(tabla, **{pk: clave})
            if not fila:
                raise ApiError(20110, f"No existe {entidad} con clave {clave}.")
            nuevo = d.get("ESTADO")
            validos = {"ALERTA": {"PENDIENTE", "REVISADA", "DESCARTADA"}, "USUARIO": {"ACTIVO", "BLOQUEADO", "INACTIVO"}}.get(entidad, {"ACTIVO", "INACTIVO"})
            if nuevo not in validos:
                raise ApiError(20111, f"Estado inválido para {entidad}: {nuevo}.")
            ant = fila["ESTADO"]
            fila["ESTADO"] = nuevo
            if entidad == "USUARIO" and nuevo == "ACTIVO":
                fila["INTENTOS_FALLIDOS"] = 0
            self._auditar(u["CI"], "UPDATE", clave, entidad, ahora, nuevos=f"ESTADO={nuevo}", anteriores=f"ESTADO={ant}")
            return f"{entidad} {clave}: estado {ant} → {nuevo}."

        for campo in cfg["req"]:
            if d.get(campo) in (None, "") and not (accion == "ACTUALIZAR" and campo not in d):
                raise ApiError(20112, f"El campo {campo} es obligatorio.")
        self._validar_entidad(u, entidad, accion, d, clave)

        if accion == "CREAR":
            fila: dict[str, Any] = {c: None for c in COLS[tabla]}
            for c in cfg["campos"]:
                v = d.get(c)
                fila[c] = None if v == "" else v
            if cfg["auto"]:
                fila[pk] = self.nid(tabla, pk)
            if cfg["estado"]:
                fila["ESTADO"] = "ACTIVO"
            if entidad == "USUARIO":
                fila.update(CLAVE_HASH=hash_clave(d["CLAVE"]), INTENTOS_FALLIDOS=0, FECHA_CREACION=ahora.date(), FECHA_CAMBIO_CLAVE=ahora.date())
            if entidad == "RUAT":
                fila.update(FECHA_REGISTRO=ahora.date(), ESTADO_REGISTRO="ACTIVO")
            self.db[tabla].append(fila)
            if entidad == "SURTIDOR":
                for c in self.db["COMBUSTIBLE"]:
                    if c["FAMILIA"] == d["FAMILIA"] and c["ESTADO"] == "ACTIVO":
                        self.db["EXISTENCIA_SURTIDOR"].append({
                            "ID_EXISTENCIA": self.nid("EXISTENCIA_SURTIDOR", "ID_EXISTENCIA"), "ID_SURTIDOR": fila[pk],
                            "ID_COMBUSTIBLE": c["ID_COMBUSTIBLE"], "CANTIDAD_DISPONIBLE": 0.0, "FECHA_ACTUALIZACION": ahora})
            self._auditar(u["CI"], "INSERT", fila[pk], entidad, ahora, nuevos=self._kv({c: fila[c] for c in cfg["campos"]}))
            if entidad == "SURTIDOR":
                return f"Surtidor creado (clave {fila[pk]}, tipo {d['FAMILIA']})."
            return f"{entidad} creado correctamente (clave {fila[pk]})."

        if accion == "ACTUALIZAR":
            fila = self.get(tabla, **{pk: clave})
            if not fila:
                raise ApiError(20110, f"No existe {entidad} con clave {clave}.")
            ant = {c: fila.get(c) for c in cfg["campos"]}
            for c in cfg["campos"]:
                if c in d and c != pk:
                    fila[c] = None if d[c] == "" else d[c]
            if entidad == "USUARIO" and d.get("CLAVE"):
                fila["CLAVE_HASH"] = hash_clave(d["CLAVE"])
                fila["FECHA_CAMBIO_CLAVE"] = ahora.date()
            self._auditar(u["CI"], "UPDATE", clave, entidad, ahora, nuevos=self._kv({c: fila[c] for c in cfg["campos"]}), anteriores=self._kv(ant))
            return f"{entidad} {clave} actualizado."
        raise ApiError(20113, f"Acción desconocida: {accion}.")

    # Acciones ELIMINAR permitidas y qué filas hijas impiden el borrado (equivalente a las FK de Oracle, ORA-02292)
    _ELIMINABLES: dict[str, list[tuple[str, str, str]]] = {
        "SURTIDOR": [
            ("DISPENSADOR", "ID_SURTIDOR", "dispensador(es)"),
            ("EXISTENCIA_SURTIDOR", "ID_SURTIDOR", "medición(es) de existencia"),
            ("DESPACHO", "ID_SURTIDOR", "despacho(s)"),
        ],
        "DISPENSADOR": [("VENTA", "ID_DISPENSADOR", "venta(s)")],
    }

    def _cambiar_estado_lote(self, u: dict, entidad: str, d: dict, clave: Any, ahora: datetime) -> str:
        """ALERTA / CAMBIAR_ESTADO_LOTE: clave = ids separados por coma. Todo o nada; solo SUPERVISOR_ANH."""
        if entidad != "ALERTA":
            raise ApiError(20113, f"Acción no permitida para {entidad}: CAMBIAR_ESTADO_LOTE.")
        if u["ROL"] != "SUPERVISOR_ANH":
            raise ApiError(20101, "Solo el Supervisor ANH puede cambiar el estado de las alertas.")
        nuevo = d.get("ESTADO")
        if nuevo not in ("PENDIENTE", "REVISADA", "DESCARTADA"):
            raise ApiError(20111, f"Estado inválido para ALERTA: {nuevo}.")
        try:
            ids = list(dict.fromkeys(int(x) for x in str(clave or "").split(",") if x.strip()))
        except ValueError:
            raise ApiError(20112, "La lista de alertas debe ser de números separados por coma.") from None
        if not ids:
            raise ApiError(20112, "No se indicó ninguna alerta.")
        filas = {i: self.get("ALERTA", ID_ALERTA=i) for i in ids}
        faltan = [str(i) for i, f in filas.items() if not f]
        if faltan:   # todo o nada: no se cambia ninguna
            raise ApiError(20110, f"No existen las alertas: {', '.join(faltan)}. No se cambió ninguna.")
        for i, fila in filas.items():
            ant = fila["ESTADO"]
            fila["ESTADO"] = nuevo
            self._auditar(u["CI"], "UPDATE", i, "ALERTA", ahora, nuevos=f"ESTADO={nuevo}", anteriores=f"ESTADO={ant}")
        return f"{len(ids)} alerta(s) pasaron a {nuevo}."

    def _eliminar(self, u: dict, entidad: str, clave: Any, ahora: datetime) -> str:
        if entidad not in self._ELIMINABLES:
            raise ApiError(20113, f"Acción no permitida para {entidad}: ELIMINAR.")
        cfg = self._ENT[entidad]
        tabla, pk = cfg["tabla"], cfg["pk"]
        fila = self.get(tabla, **{pk: clave})
        if not fila:
            raise ApiError(20110, f"No existe {entidad} con clave {clave}.")
        def _hijos(t: str, col: str) -> list:
            filas = self.where(t, **{col: clave})
            # las mediciones iniciales en 0 (las crea CREAR) no impiden borrar el surtidor
            return [x for x in filas if x.get("CANTIDAD_DISPONIBLE", 1) > 0] if t == "EXISTENCIA_SURTIDOR" else filas
        dependencias = [f"{len(hijos)} {texto}" for t, col, texto in self._ELIMINABLES[entidad] if (hijos := _hijos(t, col))]
        if dependencias:
            raise ApiError(
                20140,
                f"No se puede eliminar {entidad} {clave}: tiene " + ", ".join(dependencias)
                + " asociados (historial). No se puede eliminar: use «Inactivar» para conservar el historial.",
            )
        if entidad == "SURTIDOR":
            self.db["EXISTENCIA_SURTIDOR"][:] = [e for e in self.db["EXISTENCIA_SURTIDOR"] if e["ID_SURTIDOR"] != clave]
        self.db[tabla].remove(fila)
        self._auditar(u["CI"], "DELETE", clave, entidad, ahora, anteriores=self._kv({c: fila.get(c) for c in COLS[tabla]}))
        return f"{entidad} {clave} eliminado."

    def _validar_alcance(self, u: dict, entidad: str, accion: str, d: dict, clave: Any) -> None:
        if u["ROL"] != "ADMIN_ESTACION":
            return
        if entidad == "SURTIDOR":
            estaciones = [(self.get("SURTIDOR", ID_SURTIDOR=clave) or {}).get("ID_ESTACION")] if accion != "CREAR" else []
            if accion in ("CREAR", "ACTUALIZAR") and "ID_ESTACION" in d:
                estaciones.append(d["ID_ESTACION"])
        elif entidad == "DISPENSADOR":
            surtidores = [(self.get("DISPENSADOR", ID_DISPENSADOR=clave) or {}).get("ID_SURTIDOR")] if accion != "CREAR" else []
            if accion in ("CREAR", "ACTUALIZAR") and "ID_SURTIDOR" in d:
                surtidores.append(d["ID_SURTIDOR"])
            estaciones = [(self.get("SURTIDOR", ID_SURTIDOR=s) or {}).get("ID_ESTACION") for s in surtidores]
        else:
            return
        if not estaciones or any(e != u["ID_ESTACION"] for e in estaciones):
            raise ApiError(20102, "Solo puede gestionar la infraestructura de su propia estación.")

    def _validar_entidad(self, u: dict, entidad: str, accion: str, d: dict, clave: Any) -> None:
        crear = accion == "CREAR"
        if entidad == "PERSONA" and crear:
            if self.get("PERSONA", CI=str(d["CI"]).strip()):
                raise ApiError(20120, f"Ya existe una persona con CI {d['CI']}.")
            d["CI"] = str(d["CI"]).strip()
        if entidad == "VEHICULO":
            if crear:
                d["PLACA_VEHICULO"] = str(d["PLACA_VEHICULO"]).strip().upper()
                if self.get("VEHICULO", PLACA_VEHICULO=d["PLACA_VEHICULO"]):
                    raise ApiError(20120, f"La placa {d['PLACA_VEHICULO']} ya está registrada.")
            if "CI" in d and not self.get("PERSONA", CI=d["CI"]):
                raise ApiError(20121, "El propietario (CI) no existe en PERSONA.")
            if "ID_TIPO_VEHICULO" in d and not self.get("TIPO_VEHICULO", ID_TIPO_VEHICULO=d["ID_TIPO_VEHICULO"]):
                raise ApiError(20121, "El tipo de vehículo no existe.")
        if entidad == "RUAT":
            if crear:
                if not self.get("VEHICULO", PLACA_VEHICULO=d["PLACA_VEHICULO"]):
                    raise ApiError(20121, "La placa no está registrada en VEHICULO.")
                if self.get("RUAT", PLACA_VEHICULO=d["PLACA_VEHICULO"]):
                    raise ApiError(20120, "Esa placa ya tiene registro RUAT.")
            if float(d.get("CAPACIDAD_TANQUE") or 1) <= 0:
                raise ApiError(20122, "La capacidad del tanque debe ser mayor que cero.")
            if "CI_PROPIETARIO" in d and not self.get("PERSONA", CI=d["CI_PROPIETARIO"]):
                raise ApiError(20121, "El propietario RUAT (CI) no existe en PERSONA.")
        if entidad == "USUARIO":
            if crear:
                if not self.get("PERSONA", CI=d["CI"]):
                    raise ApiError(20121, "La persona (CI) no existe. Regístrela primero en Personas.")
                if self.get("USUARIO_SISTEMA", CI=d["CI"]):
                    raise ApiError(20120, "Esa persona ya tiene un usuario del sistema.")
                if any(r["NOMBRE_USUARIO"].lower() == str(d["NOMBRE_USUARIO"]).lower() for r in self.db["USUARIO_SISTEMA"]):
                    raise ApiError(20120, "El nombre de usuario ya existe.")
                if len(str(d.get("CLAVE") or "")) < 8:
                    raise ApiError(20123, "La contraseña inicial debe tener al menos 8 caracteres.")
            if d.get("ROL") not in ROLES:
                raise ApiError(20124, "Rol inválido.")
            rol = d["ROL"]
            if rol in ("CAJERO", "ADMIN_ESTACION") and not d.get("ID_ESTACION"):
                raise ApiError(20125, "Los roles de estación requieren una estación asignada.")
            if rol == "RESP_DESPACHO" and not d.get("ID_PLANTA"):
                raise ApiError(20125, "El rol RESP_DESPACHO requiere una planta asignada.")
            if rol not in ("CAJERO", "ADMIN_ESTACION"):
                d["ID_ESTACION"] = None
            if rol != "RESP_DESPACHO":
                d["ID_PLANTA"] = None
        if entidad == "SURTIDOR":
            if crear:
                if d.get("FAMILIA") in (None, ""):
                    raise ApiError(20112, "Dato obligatorio: FAMILIA (GASOLINA, DIESEL o GNV).")
                d["FAMILIA"] = str(d["FAMILIA"]).strip().upper()
                if d["FAMILIA"] not in ("GASOLINA", "DIESEL", "GNV"):
                    raise ApiError(20111, "FAMILIA debe ser GASOLINA, DIESEL o GNV.")
                if d.get("CAPACIDAD_MAXIMA") in (None, ""):
                    raise ApiError(20112, "Dato obligatorio: CAPACIDAD_MAXIMA.")
            if "ID_ESTACION" in d and not self.get("ESTACION_SERVICIO", ID_ESTACION=d["ID_ESTACION"]):
                raise ApiError(20121, "La estación no existe.")
            if d.get("CAPACIDAD_MAXIMA") not in (None, "") and float(d["CAPACIDAD_MAXIMA"]) <= 0:
                raise ApiError(20122, "La capacidad máxima debe ser mayor que cero.")
            if not crear:
                actual = self.get("SURTIDOR", ID_SURTIDOR=clave)
                if not actual:
                    raise ApiError(20110, f"No existe SURTIDOR con clave {clave}.")
                if d.get("CAPACIDAD_MAXIMA") not in (None, ""):
                    grupos = {c["ID_COMBUSTIBLE"]: c["GRUPO"] for c in self.db["COMBUSTIBLE"]}
                    stock = max([max(self._existencia_estimada(clave, x["ID_COMBUSTIBLE"], datetime.now()), 0)
                                 for x in self.where("DISPENSADOR", ID_SURTIDOR=clave) if grupos.get(x["ID_COMBUSTIBLE"]) == "LIQUIDO"] or [0])
                    if float(d["CAPACIDAD_MAXIMA"]) < stock:
                        raise ApiError(20122, f"La capacidad ({float(d['CAPACIDAD_MAXIMA']):g}) no puede ser menor que la existencia actual del tanque ({stock:.1f}).")
                if "ID_ESTACION" in d and d["ID_ESTACION"] != actual["ID_ESTACION"]:
                    disp_ids = {x["ID_DISPENSADOR"] for x in self.where("DISPENSADOR", ID_SURTIDOR=clave)}
                    if self.where("DESPACHO", ID_SURTIDOR=clave) or any(v["ID_DISPENSADOR"] in disp_ids for v in self.db["VENTA"]):
                        raise ApiError(20141, "No se puede cambiar de estación un surtidor con ventas o despachos registrados.")
        if entidad == "DISPENSADOR":
            actual = None if crear else self.get("DISPENSADOR", ID_DISPENSADOR=clave)
            if not crear and not actual:
                raise ApiError(20110, f"No existe DISPENSADOR con clave {clave}.")
            id_surt = d.get("ID_SURTIDOR", actual["ID_SURTIDOR"] if actual else None)
            id_comb = d.get("ID_COMBUSTIBLE", actual["ID_COMBUSTIBLE"] if actual else None)
            manguera = str(d.get("NUMERO_MANGUERA", actual["NUMERO_MANGUERA"] if actual else "")).strip()
            if not self.get("SURTIDOR", ID_SURTIDOR=id_surt):
                raise ApiError(20121, "El surtidor no existe.")
            if not self.get("COMBUSTIBLE", ID_COMBUSTIBLE=id_comb):
                raise ApiError(20121, "El combustible no existe.")
            if not manguera:
                raise ApiError(20112, "El campo NUMERO_MANGUERA es obligatorio.")
            if crear or (actual and id_comb != actual["ID_COMBUSTIBLE"]):
                self._exigir_familia(id_surt, id_comb)
            duplicado = self.get("DISPENSADOR", ID_SURTIDOR=id_surt, NUMERO_MANGUERA=manguera)
            if duplicado and (crear or duplicado["ID_DISPENSADOR"] != clave):
                raise ApiError(20120, "Ese surtidor ya tiene una manguera con ese número.")
            if actual and (id_surt != actual["ID_SURTIDOR"] or id_comb != actual["ID_COMBUSTIBLE"]):
                if self.where("VENTA", ID_DISPENSADOR=clave):
                    raise ApiError(20141, "El dispensador tiene ventas: no se puede cambiar su surtidor ni su combustible. Desactívelo y cree uno nuevo.")
            if "NUMERO_MANGUERA" in d or crear:
                d["NUMERO_MANGUERA"] = manguera
        if entidad == "PLANTA" and float(d.get("CAPACIDAD_MAXIMA") or 1) <= 0:
            raise ApiError(20122, "La capacidad máxima debe ser mayor que cero.")
        if entidad == "CONDUCTOR":
            if "CI" in d and not self.get("PERSONA", CI=d["CI"]):
                raise ApiError(20121, "La persona (CI) no existe.")
            if crear and any(r["LICENCIA"] == d["LICENCIA"] for r in self.db["CONDUCTOR"]):
                raise ApiError(20120, "Esa licencia ya está registrada.")
        if entidad == "CISTERNA":
            if crear:
                d["PLACA_CISTERNA"] = str(d["PLACA_CISTERNA"]).strip().upper()
                if self.get("CISTERNA", PLACA_CISTERNA=d["PLACA_CISTERNA"]):
                    raise ApiError(20120, "Esa placa de cisterna ya existe.")
            if "ID_EMPRESA" in d and not self.get("EMPRESA_TRANSPORTE", ID_EMPRESA=d["ID_EMPRESA"]):
                raise ApiError(20121, "La empresa no existe.")
            if "ID_CONDUCTOR" in d and not self.get("CONDUCTOR", ID_CONDUCTOR=d["ID_CONDUCTOR"]):
                raise ApiError(20121, "El conductor no existe.")
            if float(d.get("CAPACIDAD_COMBUSTIBLE") or 1) <= 0:
                raise ApiError(20122, "La capacidad debe ser mayor que cero.")
            if d.get("UNIDAD_MEDIDA") not in (None, "LITRO", "M3"):
                raise ApiError(20122, "Unidad de medida inválida (LITRO o M3).")

    def _cerrar_abiertas(self, tabla: str, nueva_inicio: date, **eq: Any) -> None:
        """Cierra la regla abierta de la misma clave (índice único de reglas abiertas)."""
        for r in self.db[tabla]:
            if r["FECHA_FIN"] is None and all(r[k] == v for k, v in eq.items()):
                if nueva_inicio <= r["FECHA_INICIO"]:
                    raise ApiError(20130, "La nueva vigencia debe empezar después del inicio de la regla abierta.")
                r["FECHA_FIN"] = nueva_inicio - timedelta(days=1)

    def _guardar_regla(self, u: dict, entidad: str, accion: str, d: dict, clave: Any, ahora: datetime) -> str:
        tabla = entidad
        pk = {"REGLA_CUPO": "ID_REGLA_CUPO", "REGLA_PRECIO": "ID_REGLA_PRECIO", "REGLA_BIDON": "ID_REGLA_BIDON"}[entidad]
        if accion == "CERRAR_VIGENCIA":
            fila = self.get(tabla, **{pk: clave})
            if not fila:
                raise ApiError(20110, "No existe la regla indicada.")
            if fila["FECHA_FIN"] is not None:
                raise ApiError(20131, "La regla ya está cerrada.")
            fin = d.get("FECHA_FIN") or ahora.date()
            if fin < fila["FECHA_INICIO"]:
                raise ApiError(20131, "La fecha de cierre no puede ser anterior al inicio.")
            fila["FECHA_FIN"] = fin
            self._auditar(u["CI"], "UPDATE", clave, "REGLA", ahora, nuevos=f"FECHA_FIN={fin}", anteriores="FECHA_FIN=", detalle="REGLA", id_ref=fila["ID_REGLA"])
            return f"Regla {clave} cerrada al {fin}."
        if accion == "CAMBIAR_SUBVENCION":
            if entidad != "REGLA_BIDON":
                raise ApiError(20113, f"Acción no permitida para {entidad}: {accion}.")
            if u["ROL"] != "ADMIN_SISTEMA":
                raise ApiError(20101, "Solo el Administrador del Sistema puede cambiar la subvención del bidón.")
            fila = self.get(tabla, **{pk: _num(clave)})
            if not fila:
                raise ApiError(20110, "No existe la regla de bidón indicada.")
            nuevo = str(d.get("ESTADO_SUBVENCION") or "").upper()
            if nuevo not in ("ACTIVA", "INACTIVA"):
                raise ApiError(20111, "ESTADO_SUBVENCION debe ser ACTIVA o INACTIVA.")
            ant = fila["ESTADO_SUBVENCION"]
            if ant == nuevo:
                raise ApiError(20111, f"La subvención de la regla {clave} ya está {nuevo}.")
            fila["ESTADO_SUBVENCION"] = nuevo
            self._auditar(u["CI"], "UPDATE", fila[pk], "REGLA", ahora, nuevos=f"ESTADO_SUBVENCION={nuevo}", anteriores=f"ESTADO_SUBVENCION={ant}",
                          detalle="REGLA", id_ref=fila["ID_REGLA"])
            return f"Subvención del bidón (regla {fila[pk]}): {ant} → {nuevo}."
        if accion != "CREAR":
            raise ApiError(20113, f"Acción no permitida para {entidad}: {accion}.")
        inicio = d.get("FECHA_INICIO")
        if not isinstance(inicio, date):
            raise ApiError(20112, "La fecha de inicio es obligatoria.")
        if entidad == "REGLA_CUPO":
            for k in ("ID_TIPO_VEHICULO", "ID_TIPO_SERVICIO", "GRUPO", "PERIODO_DIAS", "CANTIDAD_MAXIMA"):
                if d.get(k) in (None, ""):
                    raise ApiError(20112, f"El campo {k} es obligatorio.")
            if float(d["CANTIDAD_MAXIMA"]) <= 0 or int(d["PERIODO_DIAS"]) <= 0:
                raise ApiError(20122, "Cantidad y periodo deben ser mayores que cero.")
            self._cerrar_abiertas(tabla, inicio, ID_TIPO_VEHICULO=d["ID_TIPO_VEHICULO"], ID_TIPO_SERVICIO=d["ID_TIPO_SERVICIO"], GRUPO=d["GRUPO"])
            nombre = d.get("NOMBRE_REGLA") or f"CUPO {self.get('TIPO_VEHICULO', ID_TIPO_VEHICULO=d['ID_TIPO_VEHICULO'])['NOMBRE']} {d['GRUPO']}"
            cols = {k: d[k] for k in ("ID_TIPO_VEHICULO", "ID_TIPO_SERVICIO", "GRUPO", "PERIODO_DIAS", "CANTIDAD_MAXIMA")}
        elif entidad == "REGLA_PRECIO":
            if d.get("ID_COMBUSTIBLE") in (None, "") or d.get("PRECIO_SUBVENCIONADO") in (None, ""):
                raise ApiError(20112, "Combustible y precio son obligatorios.")
            if float(d["PRECIO_SUBVENCIONADO"]) < 0:
                raise ApiError(20122, "El precio no puede ser negativo.")
            self._cerrar_abiertas(tabla, inicio, ID_COMBUSTIBLE=d["ID_COMBUSTIBLE"])
            nombre = d.get("NOMBRE_REGLA") or f"PRECIO {self.get('COMBUSTIBLE', ID_COMBUSTIBLE=d['ID_COMBUSTIBLE'])['TIPO']}"
            cols = {k: d[k] for k in ("ID_COMBUSTIBLE", "PRECIO_SUBVENCIONADO")}
        else:
            for k in ("PERIODO_DIAS", "CANTIDAD_TOPE", "CANTIDAD_SUBVENCIONADA"):
                if d.get(k) in (None, ""):
                    raise ApiError(20112, f"El campo {k} es obligatorio.")
            if not (0 < float(d["CANTIDAD_SUBVENCIONADA"]) <= float(d["CANTIDAD_TOPE"])):
                raise ApiError(20122, "La cantidad subvencionada debe ser mayor que cero y no superar el tope.")
            self._cerrar_abiertas(tabla, inicio)
            nombre = d.get("NOMBRE_REGLA") or "BIDON"
            cols = {k: d[k] for k in ("PERIODO_DIAS", "CANTIDAD_TOPE", "CANTIDAD_SUBVENCIONADA")}
            cols["ESTADO_SUBVENCION"] = d.get("ESTADO_SUBVENCION") or "ACTIVA"
        id_regla = self.nid("REGLA", "ID_REGLA")
        self.db["REGLA"].append({"ID_REGLA": id_regla, "NOMBRE": str(nombre)[:120], "DESCRIPCION": d.get("DESCRIPCION")})
        fila = {c: None for c in COLS[tabla]}
        fila.update(cols)
        fila.update({pk: self.nid(tabla, pk), "ID_REGLA": id_regla, "FECHA_INICIO": inicio, "FECHA_FIN": None})
        self.db[tabla].append(fila)
        self._auditar(u["CI"], "INSERT", fila[pk], "REGLA", ahora, nuevos=self._kv({**cols, "FECHA_INICIO": inicio}), detalle="REGLA", id_ref=id_regla)
        return f"Regla creada (vigente desde {inicio}). La regla anterior de la misma clave se cerró automáticamente."

    def _guardar_precio_diario(self, u: dict, d: dict, ahora: datetime) -> str:
        for k in ("ID_COMBUSTIBLE", "FECHA", "TIPO_CAMBIO_DOLAR", "PRECIO_INTERNACIONAL_USD"):
            if d.get(k) in (None, ""):
                raise ApiError(20112, f"El campo {k} es obligatorio.")
        if float(d["TIPO_CAMBIO_DOLAR"]) <= 0 or float(d["PRECIO_INTERNACIONAL_USD"]) < 0:
            raise ApiError(20122, "Tipo de cambio y precio deben ser valores válidos.")
        if self.get("PRECIO_DIARIO_REFERENCIA", ID_COMBUSTIBLE=d["ID_COMBUSTIBLE"], FECHA=d["FECHA"]):
            raise ApiError(20120, "Ya existe un precio de referencia para ese combustible y esa fecha.")
        bs = round(float(d["PRECIO_INTERNACIONAL_USD"]) * float(d["TIPO_CAMBIO_DOLAR"]), 4)   # el cálculo lo hace la base de datos
        fila = {
            "ID_PRECIO_DIARIO": self.nid("PRECIO_DIARIO_REFERENCIA", "ID_PRECIO_DIARIO"), "ID_COMBUSTIBLE": d["ID_COMBUSTIBLE"],
            "FECHA": d["FECHA"], "TIPO_CAMBIO_DOLAR": float(d["TIPO_CAMBIO_DOLAR"]),
            "PRECIO_INTERNACIONAL_USD": float(d["PRECIO_INTERNACIONAL_USD"]), "PRECIO_INTERNACIONAL_BS": bs,
        }
        self.db["PRECIO_DIARIO_REFERENCIA"].append(fila)
        self._auditar(u["CI"], "INSERT", fila["ID_PRECIO_DIARIO"], "PRECIO_DIARIO", ahora, nuevos=self._kv(fila))
        return f"Precio internacional registrado: Bs {bs:.4f} por unidad."

    def _guardar_existencia_surtidor(self, u: dict, d: dict, ahora: datetime) -> str:
        surt = self.get("SURTIDOR", ID_SURTIDOR=d.get("ID_SURTIDOR"))
        if not surt:
            raise ApiError(20121, "El surtidor no existe.")
        if u["ROL"] == "ADMIN_ESTACION" and surt["ID_ESTACION"] != u["ID_ESTACION"]:
            raise ApiError(20102, "Solo puede registrar existencias de su propia estación.")
        if not self.where("DISPENSADOR", ID_SURTIDOR=surt["ID_SURTIDOR"], ID_COMBUSTIBLE=d.get("ID_COMBUSTIBLE")):
            raise ApiError(20121, "El surtidor no tiene dispensador de ese combustible.")
        cant = float(d.get("CANTIDAD_DISPONIBLE", -1))
        if cant < 0:
            raise ApiError(20122, "La cantidad no puede ser negativa.")
        if surt["CAPACIDAD_MAXIMA"] is not None and cant > surt["CAPACIDAD_MAXIMA"]:
            raise ApiError(20122, "La medición supera la capacidad máxima del surtidor.")
        fila = {
            "ID_EXISTENCIA": self.nid("EXISTENCIA_SURTIDOR", "ID_EXISTENCIA"), "ID_SURTIDOR": surt["ID_SURTIDOR"],
            "ID_COMBUSTIBLE": d["ID_COMBUSTIBLE"], "CANTIDAD_DISPONIBLE": cant, "FECHA_ACTUALIZACION": ahora,
        }
        self.db["EXISTENCIA_SURTIDOR"].append(fila)
        self._auditar(u["CI"], "INSERT", fila["ID_EXISTENCIA"], "EXISTENCIA_SURTIDOR", ahora, nuevos=self._kv(fila))
        return "Medición de existencia registrada."

    def _guardar_existencia_planta(self, u: dict, d: dict, ahora: datetime) -> str:
        if d.get("ID_PLANTA") != u["ID_PLANTA"]:
            raise ApiError(20102, "Solo puede registrar existencias de su propia planta.")
        pl = self.get("PLANTA_ALMACENAMIENTO", ID_PLANTA=d["ID_PLANTA"])
        if not pl or not self.get("COMBUSTIBLE", ID_COMBUSTIBLE=d.get("ID_COMBUSTIBLE")):
            raise ApiError(20121, "Planta o combustible inexistente.")
        cant = float(d.get("CANTIDAD_DISPONIBLE", -1))
        if cant < 0 or cant > pl["CAPACIDAD_MAXIMA"]:
            raise ApiError(20122, "La cantidad debe estar entre 0 y la capacidad máxima de la planta.")
        fila = {
            "ID_EXISTENCIA_PLANTA": self.nid("EXISTENCIA_PLANTA", "ID_EXISTENCIA_PLANTA"), "ID_PLANTA": d["ID_PLANTA"],
            "ID_COMBUSTIBLE": d["ID_COMBUSTIBLE"], "CANTIDAD_DISPONIBLE": cant, "FECHA_ACTUALIZACION": ahora,
        }
        self.db["EXISTENCIA_PLANTA"].append(fila)
        self._auditar(u["CI"], "INSERT", fila["ID_EXISTENCIA_PLANTA"], "EXISTENCIA_PLANTA", ahora, nuevos=self._kv(fila))
        return "Existencia de planta registrada."
