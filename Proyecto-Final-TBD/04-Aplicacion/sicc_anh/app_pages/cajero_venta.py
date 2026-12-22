"""Registrar venta - rol CAJERO.

La pantalla solo captura datos y muestra el resultado. La liquidación (cupo, precio subvencionado o
internacional, tramos, alertas, rechazo por carga mayor que el tanque) la calcula Oracle:
PKG_API.cotizar_venta (vista previa, sin guardar) y PKG_API.registrar_venta -> PKG_OPERACIONES.registrar_venta
(guarda y audita).
"""

from __future__ import annotations

import re
from typing import Any

import pandas as pd
import streamlit as st

from core.db import DataService
from core.ui import SEMAFORO, bs, render_page_header, require_role, tabla

user = require_role(["CAJERO"])
svc = DataService()

estaciones = svc.listar("ESTACIONES")
est_nombre = str(estaciones.iloc[0]["NOMBRE"]) if not estaciones.empty else "Mi estación"

render_page_header(
    "Registrar venta de combustible",
    f"{est_nombre} · Cajero: {user['NOMBRE_USUARIO']} · La liquidación la realiza la base de datos (PL/SQL).",
    icon=":material/point_of_sale:",
)

disp = svc.listar("DISPENSADORES")
disp = disp[disp["ESTADO"] == "ACTIVO"].reset_index(drop=True)
if disp.empty:
    st.warning("Su estación no tiene dispensadores activos.", icon=":material/warning:")
    st.stop()

ALERTAS_TXT = {
    "SIN_HUELLA": "Huella no verificada",
    "COMPRADOR_NO_PROPIETARIO": "Comprador distinto al propietario",
    "CARGA_EXCEDE_TANQUE": "Carga mayor que el tanque",
    "PROPIETARIO_NO_COINCIDE": "Propietario RUAT no coincide",
    "BIDON_TOPE_EXCEDIDO": "Tope de bidón excedido",
    "BIDON_NO_PERMITIDO": "Bidón no permitido para este combustible",
    "COMPRAS_SIMULTANEAS": "Compras simultáneas",
}


def _codigos_alerta(r: dict[str, Any] | None) -> list[str]:
    """Las alertas llegan como códigos (Oracle) o como dicts {tipo, ...} (cotización del Modo Demo)."""
    if not r:
        return []
    return [a["tipo"] if isinstance(a, dict) else str(a) for a in (r.get("alertas") or [])]


def _excede_tanque(r: dict[str, Any] | None) -> bool:
    return bool(r) and r.get("estado") == "RECHAZADA" and (
        "CARGA_EXCEDE_TANQUE" in _codigos_alerta(r) or "CARGA_EXCEDE_TANQUE" in str(r.get("mensaje") or ""))


def _texto_tanque(r: dict[str, Any], cantidad: float, unidad: str) -> str:
    """Mensaje para el cajero: 'La cantidad (90 L) supera la capacidad del tanque (80 L). La venta no se puede realizar.'"""
    msg = re.sub(r"^\s*CARGA_EXCEDE_TANQUE\s*[:\-]\s*", "", str(r.get("mensaje") or "")).strip()
    if "supera la capacidad" in msg:
        return msg
    cap = r.get("capacidad_tanque")
    cap_txt = f" ({float(cap):g} {unidad})" if cap is not None else ""
    return f"La cantidad ({cantidad:g} {unidad}) supera la capacidad del tanque{cap_txt}. La venta no se puede realizar."


def _aviso_tanque(texto: str) -> None:
    txt, fondo = SEMAFORO["critico"]
    st.markdown(
        f"<div role='alert' style='background:{fondo};color:{txt};border:1px solid {txt};border-left:6px solid {txt};"
        f"border-radius:10px;padding:0.8rem 1rem;font-weight:600;'>⛔ {texto}</div>",
        unsafe_allow_html=True,
    )


col_form, col_res = st.columns([1.3, 1.1], vertical_alignment="top")

with col_form:
    with st.container(border=True):
        st.subheader("Datos de la venta", icon=":material/local_gas_station:")
        idx = st.selectbox("Dispensador", disp.index.tolist(), format_func=lambda i: str(disp.loc[i, "DISPENSADOR_LABEL"]), key="cj_disp",
                           help="Surtidor y manguera desde la que se despacha; define el combustible.")
        sel = disp.loc[idx]
        unidad = str(sel["UNIDAD"])
        ci = st.text_input("CI del comprador", placeholder="Ej. 1000001", key="cj_ci")
        es_bidon = st.checkbox("Venta en bidón (sin placa)", key="cj_bidon",
                               help="Bidón: venta en recipiente, sin vehículo. Tiene su propio tope por periodo y no se permite para GAS.")
        placa = st.text_input("Placa del vehículo", placeholder="Ej. 1234ABC", disabled=es_bidon, key="cj_placa",
                              help="Debe estar registrada en el RUAT (Registro Único para la Administración Tributaria) con la capacidad del tanque.")
        cantidad = st.number_input(f"Cantidad ({unidad})", min_value=0.5, max_value=2000.0, value=20.0, step=1.0, key="cj_cant",
                                   help="No puede superar la capacidad del tanque del vehículo según el RUAT.")
        huella = st.checkbox("Huella digital verificada (lector biométrico)", value=True, key="cj_huella",
                             help="Sin huella verificada la venta se cobra a precio internacional (sin subvención).")
        c1, c2 = st.columns(2)
        cotizar = c1.button("Calcular", icon=":material/calculate:", width="stretch", key="cj_cotizar",
                            help="Vista previa: muestra cupo, precio y avisos sin guardar nada.")
        guardar = c2.button("Guardar venta", type="primary", icon=":material/check_circle:", width="stretch", key="cj_guardar")
        st.caption("**Cupo**: cantidad a precio subvencionado que le queda a la persona en el periodo; lo que exceda se cobra a precio internacional.")

args = dict(
    id_dispensador=int(sel["ID_DISPENSADOR"]),
    ci=ci.strip(),
    placa=None if es_bidon else (placa.strip().upper() or None),
    cantidad=float(cantidad),
    huella_ok=bool(huella),
)


@st.dialog("Confirmar venta")
def _confirmar_venta(args: dict[str, Any], dispensador: str, unidad: str) -> None:
    st.markdown(
        f"- **Dispensador:** {dispensador}\n"
        f"- **CI del comprador:** {args['ci']}\n"
        f"- **Placa:** {args['placa'] or '— (venta en bidón)'}\n"
        f"- **Cantidad:** {args['cantidad']:g} {unidad}\n"
        f"- **Huella verificada:** {'Sí' if args['huella_ok'] else 'No'}"
    )
    with st.spinner("Calculando la liquidación…"):
        prev = svc.cotizar_venta(**args)
    if _excede_tanque(prev):
        _aviso_tanque(_texto_tanque(prev, args["cantidad"], unidad))
    elif prev.get("estado") in ("ERROR", "RECHAZADA"):
        st.error(prev.get("mensaje") or "La venta sería rechazada.", icon=":material/error:")
    elif prev.get("tramos"):
        st.metric("Total a pagar", bs(float(pd.DataFrame(prev["tramos"])["MONTO_TOTAL"].sum())), border=True)
    a, b = st.columns(2)
    if a.button("Cancelar", width="stretch", key="cj_conf_no"):
        st.rerun()
    if b.button("Confirmar y guardar", type="primary", icon=":material/check:", width="stretch", key="cj_conf_si"):
        with st.spinner("Registrando la venta…"):
            r = svc.registrar_venta(**args)
        st.session_state["cj_msg"] = ("guardada", r["mensaje"], r, _codigos_alerta(r))
        if r.get("estado") in ("OK", "PARCIAL"):
            st.toast("Venta registrada.", icon=":material/check_circle:")
        st.rerun()


if guardar or cotizar:
    if not args["ci"]:
        st.session_state["cj_msg"] = ("error", "Ingrese el CI del comprador.", None, [])
    elif not es_bidon and not args["placa"]:
        st.session_state["cj_msg"] = ("error", "Ingrese la placa o marque venta en bidón.", None, [])
    elif guardar:
        _confirmar_venta(args, str(sel["DISPENSADOR_LABEL"]), unidad)
    else:
        with st.spinner("Calculando…"):
            r = svc.cotizar_venta(**args)
        st.session_state["cj_msg"] = ("cotizacion", r["mensaje"], r, _codigos_alerta(r))

with col_res:
    with st.container(border=True):
        st.subheader("Resultado de la liquidación", icon=":material/receipt_long:")
        m = st.session_state.get("cj_msg")
        if not m:
            st.caption("Pulse **Calcular** para ver cómo se liquidaría la venta, o **Guardar venta** para registrarla.")
        else:
            tipo, mensaje, r, alertas = m
            if _excede_tanque(r):
                _aviso_tanque(_texto_tanque(r, float(cantidad), unidad))
                if tipo == "guardada":
                    st.caption("No se registró ninguna venta.")
            elif tipo == "error" or (r and r.get("estado") in ("ERROR", "RECHAZADA")):
                st.error(mensaje, icon=":material/error:")
            elif r and r.get("estado") == "PARCIAL":
                st.warning(mensaje, icon=":material/warning:")
            else:
                (st.success if tipo == "guardada" else st.info)(
                    ("Venta registrada. " if tipo == "guardada" else "Vista previa (no se guardó nada). ") + mensaje,
                    icon=":material/check_circle:" if tipo == "guardada" else ":material/info:",
                )
            if r and r.get("tramos") and not _excede_tanque(r):
                tr = pd.DataFrame(r["tramos"])
                tabla(tr[["TIPO_PRECIO", "CANTIDAD", "PRECIO_UNITARIO", "MONTO_TOTAL"]], alt="Tramos de la venta")
                st.metric("Total a pagar", bs(float(tr["MONTO_TOTAL"].sum())), border=True)
            if tipo == "guardada" and r and r.get("id_venta_1"):
                ids = [str(x) for x in (r.get("id_venta_1"), r.get("id_venta_2")) if x]
                st.caption("Comprobante(s) de venta: " + ", ".join(ids))
            if alertas:
                etiqueta = "Alertas generadas" if tipo == "guardada" else "Alertas que se generarían"
                color = "red" if "CARGA_EXCEDE_TANQUE" in alertas else "orange"   # texto que se ajusta en pantallas angostas
                st.markdown(f":{color}[:material/warning: **{etiqueta}:** " + ", ".join(ALERTAS_TXT.get(a, a) for a in alertas) + "]")
