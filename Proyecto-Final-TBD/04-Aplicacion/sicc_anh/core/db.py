"""Capa de acceso a datos de SICC - ANH Bolivia.

REGLA DE DISEÑO: la interfaz NO contiene lógica de negocio. Todo lo que importa
(cupos, precios, alertas, permisos por rol y alcance, validaciones) se ejecuta en
Oracle mediante PL/SQL:

    PKG_OPERACIONES.registrar_venta / registrar_despacho   (reglas de negocio, ya existente)
    PKG_API                                                 (sesión, permisos, consultas, altas y cambios)

Esta clase solo llama a esos procedimientos y entrega DataFrames a las pantallas.
Si Oracle no está disponible se usa el Modo Demo (core/demo_engine.py), que replica
el mismo contrato con el esquema real; no es la lógica oficial.

El usuario de conexión a Oracle debe ser USR_APP (rol ROL_APP con EXECUTE sobre
PKG_API), nunca COMB (dueño del esquema).
"""

from __future__ import annotations

import json
import re
from datetime import date, datetime
from typing import Any

import oracledb
import pandas as pd
import streamlit as st

from core.demo_engine import ApiError, DemoEngine


# ----------------------------------------------------------------------
# Conexión a Oracle (credenciales solo desde .streamlit/secrets.toml)
# ----------------------------------------------------------------------
def get_oracle_config() -> dict[str, Any]:
    try:
        return dict(st.secrets.get("oracle", {}))
    except Exception:
        return {}


@st.cache_resource(show_spinner=False)
def _oracle_pool() -> oracledb.ConnectionPool:
    cfg = get_oracle_config()
    dsn = oracledb.makedsn(cfg["host"], int(cfg.get("port", 1521)), service_name=cfg.get("service_name", "FREEPDB1"))
    return oracledb.create_pool(
        user=cfg["user"], password=cfg["password"], dsn=dsn, min=1, max=4, increment=1,
        tcp_connect_timeout=float(cfg.get("connect_timeout", 5)),
    )


def test_oracle_connection() -> tuple[bool, str]:
    """Abre y cierra una conexión corta contra Oracle para validar la configuración."""
    cfg = get_oracle_config()
    if not cfg or not cfg.get("host"):
        return False, "No hay configuración [oracle] en .streamlit/secrets.toml"
    try:
        with _oracle_pool().acquire() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT 1 FROM DUAL")
                cur.fetchone()
        return True, f"Conectado a Oracle ({cfg.get('service_name', 'FREEPDB1')})"
    except Exception as exc:
        _oracle_pool.clear()
        return False, f"Oracle no accesible ({exc.__class__.__name__})"


def _api() -> str:
    """Nombre calificado del paquete: USR_APP no es dueño del esquema, así que `PKG_API` sin esquema falla (ORA-06550).

    El esquema dueño es COMB; se puede cambiar con `schema = "..."` en la sección [oracle] de secrets.toml.
    """
    esquema = str(get_oracle_config().get("schema") or "COMB").strip().upper()
    if not re.fullmatch(r"[A-Z][A-Z0-9_$#]{0,127}", esquema):
        esquema = "COMB"
    return f"{esquema}.PKG_API"


def _error_oracle(exc: Exception) -> str:
    """Extrae el texto legible de un ORA-20xxx lanzado por PKG_API / PKG_OPERACIONES."""
    texto = str(exc)
    m = re.search(r"ORA-20\d{3}:\s*([^\n]+)", texto)
    return m.group(1).strip() if m else f"Error de base de datos: {texto.splitlines()[0] if texto else exc.__class__.__name__}"


def _cursor_a_df(cur: oracledb.Cursor) -> pd.DataFrame:
    cols = [d[0].upper() for d in cur.description]
    return pd.DataFrame(cur.fetchall(), columns=cols)


def _json(obj: Any) -> str:
    def conv(o: Any) -> Any:
        if isinstance(o, (datetime, date)):
            return o.isoformat()
        return str(o)

    return json.dumps(obj, default=conv, ensure_ascii=False)


_TEXTOS_BIDON = {"BIDON", "BIDÓN"}


def _limpiar_bidon(df: pd.DataFrame) -> pd.DataFrame:
    """Ventas en bidón: TIPO_VEHICULO y TIPO_SERVICIO van vacíos (NULL), nunca con el texto "BIDÓN".

    La base de datos ya debe devolverlos en NULL (ver 15_PKG_API_Surtidores_Dispensadores.sql); esto solo
    protege la pantalla si una versión anterior de PKG_API.listar todavía los rellena con ese texto.
    """
    if df.empty:
        return df
    es_bidon = pd.Series(False, index=df.index)
    if "ES_BIDON" in df.columns:
        es_bidon |= df["ES_BIDON"].fillna(0).astype(bool)
    if "ID_REGLA_BIDON" in df.columns:
        es_bidon |= df["ID_REGLA_BIDON"].notna()
    for col in ("TIPO_VEHICULO", "TIPO_SERVICIO"):
        if col in df.columns:
            literal = df[col].astype("string").str.strip().str.upper().isin(_TEXTOS_BIDON).fillna(False)
            df[col] = df[col].mask(es_bidon | literal, None)
    return df


@st.cache_data(ttl=15, show_spinner=False)
def _oracle_listar(id_usuario: int, conjunto: str, filtros_json: str) -> pd.DataFrame:
    with _oracle_pool().acquire() as conn:
        with conn.cursor() as cur:
            out = conn.cursor()
            cur.callproc(f"{_api()}.listar", [id_usuario, conjunto, filtros_json, out])
            return _cursor_a_df(out)


@st.cache_data(ttl=60, show_spinner=False)
def _oracle_dash(id_usuario: int, indicador: str, filtros_json: str) -> pd.DataFrame:
    """PKG_DASH.consultar: indicadores del dashboard gerencial (solo SUPERVISOR_ANH, validado en Oracle)."""
    paquete = _api().rsplit(".", 1)[0] + ".PKG_DASH"
    with _oracle_pool().acquire() as conn:
        with conn.cursor() as cur:
            out = conn.cursor()
            cur.callproc(f"{paquete}.consultar", [id_usuario, indicador, filtros_json, out])
            return _cursor_a_df(out)


# ----------------------------------------------------------------------
# Motor del Modo Demo (una sola instancia por proceso del servidor)
# ----------------------------------------------------------------------
@st.cache_resource(show_spinner="Preparando datos de demostración…")
def get_demo_engine() -> DemoEngine:
    from core.mock_data import construir_demo

    return construir_demo()


def reiniciar_demo() -> None:
    get_demo_engine.clear()


def ensure_demo_ready() -> None:
    get_demo_engine()


class DataService:
    """Punto único de acceso a datos para todas las pantallas."""

    def __init__(self) -> None:
        self.mode: str = st.session_state.get("db_mode", "DEMO")
        user = st.session_state.get("auth_user") or {}
        self.uid: int | None = int(user["ID_USUARIO"]) if user.get("ID_USUARIO") is not None else None

    @property
    def is_oracle(self) -> bool:
        return self.mode == "ORACLE"

    @property
    def engine(self) -> DemoEngine:
        return get_demo_engine()

    def _requerir_sesion(self) -> int:
        if self.uid is None:
            raise ApiError(20100, "Sesión no iniciada.")
        return self.uid

    # ------------------------------------------------------------------
    # Sesión
    # ------------------------------------------------------------------
    def authenticate_user(self, username: str, password: str) -> tuple[str, str, dict[str, Any] | None]:
        """PKG_API.iniciar_sesion: valida la clave (hash con sal) y devuelve el usuario de sesión."""
        if self.is_oracle:
            try:
                with _oracle_pool().acquire() as conn:
                    with conn.cursor() as cur:
                        estado, mensaje, out = cur.var(oracledb.STRING, 30), cur.var(oracledb.STRING, 300), conn.cursor()
                        cur.callproc(f"{_api()}.iniciar_sesion", [username.strip(), password, None, estado, mensaje, out])
                        conn.commit()
                        df = _cursor_a_df(out)
                        user = df.iloc[0].to_dict() if not df.empty else None
                        if user:
                            user = {k: (None if pd.isna(v) else v) for k, v in user.items()}
                        return (estado.getvalue() or "CREDENCIALES"), (mensaje.getvalue() or ""), user
            except Exception as exc:
                return "ERROR", _error_oracle(exc), None
        return self.engine.iniciar_sesion(username, password)

    def quick_demo_user(self, rol: str) -> dict[str, Any] | None:
        """Solo Modo Demo: acceso rápido por rol (no existe en Oracle)."""
        return None if self.is_oracle else self.engine.sesion_demo(rol)

    # ------------------------------------------------------------------
    # Lecturas: PKG_API.listar
    # ------------------------------------------------------------------
    def listar(self, conjunto: str, **filtros: Any) -> pd.DataFrame:
        uid = self._requerir_sesion()
        try:
            if self.is_oracle:
                df = _oracle_listar(uid, conjunto, _json(filtros)).copy()
            else:
                df = self.engine.listar(uid, conjunto, filtros)
            return _limpiar_bidon(df) if conjunto == "VENTAS" else df
        except ApiError as exc:
            st.error(exc.mensaje, icon=":material/gavel:")
            st.stop()
        except oracledb.Error as exc:
            st.error(_error_oracle(exc), icon=":material/error:")
            st.stop()

    def dash(self, indicador: str, **filtros: Any) -> pd.DataFrame:
        """Indicador del dashboard gerencial (PKG_DASH.consultar). Solo existe en modo Oracle."""
        uid = self._requerir_sesion()
        if not self.is_oracle:
            return pd.DataFrame()
        try:
            return _oracle_dash(uid, indicador, _json({k: v for k, v in filtros.items() if v is not None})).copy()
        except oracledb.Error as exc:
            st.error(_error_oracle(exc), icon=":material/error:")
            st.stop()

    # ------------------------------------------------------------------
    # Escrituras: PKG_API.guardar
    # ------------------------------------------------------------------
    def guardar(self, entidad: str, accion: str, datos: dict[str, Any] | None = None, clave: Any = None) -> tuple[bool, str]:
        uid = self._requerir_sesion()
        datos = datos or {}
        if self.is_oracle:
            try:
                with _oracle_pool().acquire() as conn:
                    with conn.cursor() as cur:
                        estado, mensaje = cur.var(oracledb.STRING, 30), cur.var(oracledb.STRING, 500)
                        cur.callproc(f"{_api()}.guardar", [uid, entidad, accion, None if clave is None else str(clave), _json(datos), estado, mensaje])
                        ok = (estado.getvalue() or "") == "OK"
                        conn.commit() if ok else conn.rollback()
                        if ok:
                            st.cache_data.clear()
                        return ok, mensaje.getvalue() or ""
            except Exception as exc:
                return False, _error_oracle(exc)
        return self.engine.guardar(uid, entidad, accion, datos, clave)

    def cambiar_estado(self, entidad: str, clave: Any, estado: str) -> tuple[bool, str]:
        return self.guardar(entidad, "CAMBIAR_ESTADO", {"ESTADO": estado}, clave)

    def eliminar(self, entidad: str, clave: Any) -> tuple[bool, str]:
        """PKG_API.guardar(..., 'ELIMINAR', ...): la base de datos rechaza el borrado si hay filas dependientes."""
        return self.guardar(entidad, "ELIMINAR", {}, clave)

    def editar(self, entidad: str, clave: Any, datos: dict[str, Any]) -> tuple[bool, str]:
        """PKG_API.guardar(..., 'EDITAR', ...): SURTIDOR (CAPACIDAD_MAXIMA) y DISPENSADOR (ID_COMBUSTIBLE, NUMERO_MANGUERA)."""
        return self.guardar(entidad, "EDITAR", datos, clave)

    def cambiar_estado_lote(self, entidad: str, claves: list[Any], estado: str) -> tuple[bool, str]:
        """PKG_API.guardar(..., 'CAMBIAR_ESTADO_LOTE', ...): una sola llamada con las claves separadas por coma.

        Todo o nada dentro de cada tanda de 500.
        """
        # La base acepta como maximo 500 alertas por llamada (y la lista de ids debe caber en un VARCHAR2).
        # Con mas de 500 se envia en tandas de 500: cada tanda es atomica; si una falla se detiene.
        ids = [int(k) for k in dict.fromkeys(claves)]
        TANDA = 500
        hechas = 0
        for i in range(0, len(ids), TANDA):
            ok, msg = self.guardar(entidad, "CAMBIAR_ESTADO_LOTE", {"ESTADO": estado},
                                   ",".join(str(k) for k in ids[i:i + TANDA]))
            if not ok:
                if hechas:
                    msg = f"Se cambiaron {hechas} alerta(s) antes del error. {msg}"
                return False, msg
            hechas += len(ids[i:i + TANDA])
        return True, f"{hechas} alerta(s) pasaron a {estado}."

    def cambiar_subvencion_bidon(self, id_regla_bidon: int, estado_subvencion: str) -> tuple[bool, str]:
        """PKG_API.guardar('REGLA_BIDON', 'CAMBIAR_SUBVENCION', ...): ACTIVA o INACTIVA. Solo ADMIN_SISTEMA."""
        return self.guardar("REGLA_BIDON", "CAMBIAR_SUBVENCION", {"ESTADO_SUBVENCION": estado_subvencion}, int(id_regla_bidon))

    # ------------------------------------------------------------------
    # Operaciones de negocio: PKG_API -> PKG_OPERACIONES
    # ------------------------------------------------------------------
    def cotizar_venta(self, id_dispensador: int, ci: str, placa: str | None, cantidad: float, huella_ok: bool) -> dict[str, Any]:
        """Vista previa de la liquidación sin guardar nada (PKG_API.cotizar_venta)."""
        uid = self._requerir_sesion()
        if self.is_oracle:
            try:
                with _oracle_pool().acquire() as conn:
                    with conn.cursor() as cur:
                        estado, mensaje = cur.var(oracledb.STRING, 30), cur.var(oracledb.STRING, 500)
                        disp, asig, acept, out = cur.var(oracledb.NUMBER), cur.var(oracledb.NUMBER), cur.var(oracledb.NUMBER), conn.cursor()
                        cur.callproc(f"{_api()}.cotizar_venta", [uid, id_dispensador, ci.strip(), placa or None, float(cantidad), 1 if huella_ok else 0,
                                                              estado, mensaje, disp, asig, acept, out])
                        tr = _cursor_a_df(out)
                        return {
                            "estado": estado.getvalue(), "mensaje": mensaje.getvalue(), "cupo_disponible": float(disp.getvalue() or 0),
                            "cupo_asignado": float(asig.getvalue() or 0), "cantidad_aceptada": float(acept.getvalue() or 0),
                            "tramos": tr.to_dict("records"),
                        }
            except Exception as exc:
                return {"estado": "ERROR", "mensaje": _error_oracle(exc), "tramos": [], "cupo_disponible": 0.0, "cupo_asignado": 0.0, "cantidad_aceptada": 0.0}
        try:
            return self.engine.registrar_venta(uid, id_dispensador, ci, placa, cantidad, 1 if huella_ok else 0, solo_cotizar=True)
        except ApiError as exc:
            return {"estado": "ERROR", "mensaje": exc.mensaje, "tramos": [], "cupo_disponible": 0.0, "cupo_asignado": 0.0, "cantidad_aceptada": 0.0}

    def registrar_venta(self, id_dispensador: int, ci: str, placa: str | None, cantidad: float, huella_ok: bool) -> dict[str, Any]:
        uid = self._requerir_sesion()
        if self.is_oracle:
            try:
                with _oracle_pool().acquire() as conn:
                    with conn.cursor() as cur:
                        estado, mensaje, alertas = cur.var(oracledb.STRING, 30), cur.var(oracledb.STRING, 500), cur.var(oracledb.STRING, 500)
                        v1, v2 = cur.var(oracledb.NUMBER), cur.var(oracledb.NUMBER)
                        cur.callproc(f"{_api()}.registrar_venta", [uid, id_dispensador, ci.strip(), placa or None, float(cantidad), 1 if huella_ok else 0,
                                                                None, estado, mensaje, v1, v2, alertas])
                        conn.commit()
                        st.cache_data.clear()
                        return {
                            "estado": estado.getvalue(), "mensaje": mensaje.getvalue(), "id_venta_1": v1.getvalue(), "id_venta_2": v2.getvalue(),
                            "alertas": [a for a in (alertas.getvalue() or "").split(",") if a],
                        }
            except Exception as exc:
                return {"estado": "ERROR", "mensaje": _error_oracle(exc), "id_venta_1": None, "id_venta_2": None, "alertas": []}
        try:
            r = self.engine.registrar_venta(uid, id_dispensador, ci, placa, cantidad, 1 if huella_ok else 0)
            r["alertas"] = [a["tipo"] for a in r["alertas"]]
            return r
        except ApiError as exc:
            return {"estado": "ERROR", "mensaje": exc.mensaje, "id_venta_1": None, "id_venta_2": None, "alertas": []}

    def registrar_despacho(self, id_planta: int, placa_cisterna: str | None, id_surtidor: int, id_combustible: int, cantidad: float) -> dict[str, Any]:
        uid = self._requerir_sesion()
        if self.is_oracle:
            try:
                with _oracle_pool().acquire() as conn:
                    with conn.cursor() as cur:
                        estado, mensaje, idd = cur.var(oracledb.STRING, 30), cur.var(oracledb.STRING, 500), cur.var(oracledb.NUMBER)
                        cur.callproc(f"{_api()}.registrar_despacho", [uid, id_planta, placa_cisterna or None, id_surtidor, id_combustible, float(cantidad),
                                                                   None, estado, mensaje, idd])
                        conn.commit()
                        st.cache_data.clear()
                        return {"estado": estado.getvalue(), "mensaje": mensaje.getvalue(), "id_despacho": idd.getvalue()}
            except Exception as exc:
                return {"estado": "ERROR", "mensaje": _error_oracle(exc), "id_despacho": None}
        try:
            return self.engine.registrar_despacho(uid, id_planta, placa_cisterna, id_surtidor, id_combustible, cantidad)
        except ApiError as exc:
            return {"estado": "ERROR", "mensaje": exc.mensaje, "id_despacho": None}

    def consultar_cupo(self, termino: str, grupo: str = "LIQUIDO") -> dict[str, Any] | None:
        """PKG_API.consultar_cupo: ficha de la persona, vehículos, cupo del periodo y consumo."""
        uid = self._requerir_sesion()
        if self.is_oracle:
            try:
                with _oracle_pool().acquire() as conn:
                    with conn.cursor() as cur:
                        c_per, c_veh, c_cupo, c_bid, c_his = (conn.cursor() for _ in range(5))
                        cur.callproc(f"{_api()}.consultar_cupo", [uid, termino, grupo, c_per, c_veh, c_cupo, c_bid, c_his])
                        per = _cursor_a_df(c_per)
                        if per.empty:
                            return None
                        cupo = {k.lower(): (None if pd.isna(v) else v) for k, v in _cursor_a_df(c_cupo).iloc[0].to_dict().items()}
                        bid = _cursor_a_df(c_bid)
                        veh = _cursor_a_df(c_veh)
                        if "ES_REFERENCIA" in veh.columns:       # Oracle devuelve 0/1; la tabla espera True/False
                            veh["ES_REFERENCIA"] = veh["ES_REFERENCIA"].astype(bool)
                        return {
                            "persona": per.iloc[0].to_dict(), "vehiculos": veh, "cupo": cupo,
                            "bidon": ({k.lower(): v for k, v in bid.iloc[0].to_dict().items()} if not bid.empty else None),
                            "historial": _cursor_a_df(c_his),
                        }
            except Exception as exc:
                st.error(_error_oracle(exc), icon=":material/error:")
                return None
        try:
            return self.engine.consultar_cupo(uid, termino, grupo)
        except ApiError as exc:
            st.error(exc.mensaje, icon=":material/gavel:")
            return None
