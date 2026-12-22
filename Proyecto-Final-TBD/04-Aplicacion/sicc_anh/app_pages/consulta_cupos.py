"""Consulta de cupo y consumos por persona (solo lectura) - SUPERVISOR_ANH y ADMIN_ESTACION.

Todo el cálculo (vehículo de referencia, bloque vigente, consumo y saldo) lo hace PKG_API.consultar_cupo
con la misma lógica que usa registrar_venta. Esta pantalla solo muestra el resultado.
"""

from __future__ import annotations

import pandas as pd
import streamlit as st

from core.charts import echarts_daily_line
from core.db import DataService
from core.ui import fecha_es, numero_es, render_page_header, require_role, tabla

user = require_role(["SUPERVISOR_ANH", "ADMIN_ESTACION"])
svc = DataService()

render_page_header(
    "Consulta de cupo y consumos por persona",
    "Saldo subvencionado del periodo vigente, vehículos asociados e historial de compras (solo lectura).",
    icon=":material/person_search:",
)

with st.container(border=True):
    c1, c2 = st.columns([2.5, 1])
    query = c1.text_input("Buscar por CI, nombre o placa", placeholder="Ej. 1000001, Quispe o 1234ABC", key="cupo_search")
    grupo = c2.segmented_control("Grupo combustible", ["LIQUIDO", "GAS"], default="LIQUIDO", key="cupo_grupo",
                                 help="El cupo se controla por separado para líquidos (gasolina, diésel) y gas (GNV).") or "LIQUIDO"

if not query.strip():
    st.info("Escriba un CI, un nombre o una placa para consultar.", icon=":material/search:")
    st.stop()

res = svc.consultar_cupo(query, grupo)
if not res:
    st.warning("No se encontró ninguna persona o placa coincidente.", icon=":material/warning:")
    st.stop()

p, cupo = res["persona"], res["cupo"]
unidad = "L" if grupo == "LIQUIDO" else "m³"

col_f, col_c = st.columns([1.2, 1.8])
with col_f:
    with st.container(border=True):
        st.subheader(f"{p['NOMBRE']} {p['APELLIDO']}", icon=":material/badge:")
        st.table({
            "CI": str(p["CI"]),
            "Teléfono": str(p.get("TELEFONO") or "—"),
            "Estado": f":green-badge[{p['ESTADO']}]" if p["ESTADO"] == "ACTIVO" else f":red-badge[{p['ESTADO']}]",
        }, border="horizontal")
with col_c:
    with st.container(border=True):
        st.subheader(f"Cupo del periodo ({grupo})", icon=":material/speed:",
                     help="Cupo: cantidad máxima a precio subvencionado en el periodo, según el vehículo de referencia (el de mayor tanque en el RUAT). "
                          "Solo cuenta si la huella fue verificada; lo demás se cobra a precio internacional.")
        if not cupo.get("tiene_regla"):
            st.info("No hay cupo subvencionado aplicable (sin vehículo de referencia o sin regla vigente).", icon=":material/info:")
        else:
            m1, m2, m3 = st.columns(3)
            m1.metric("Cupo asignado", f"{numero_es(cupo['cupo_asignado'], 1)} {unidad}")
            m2.metric("Consumido", f"{numero_es(cupo['consumido'], 1)} {unidad}")
            m3.metric("Saldo", f"{numero_es(cupo['saldo'], 1)} {unidad}")
            pct = min(1.0, cupo["consumido"] / cupo["cupo_asignado"]) if cupo["cupo_asignado"] else 0.0
            st.progress(pct, text=f"Bloque {fecha_es(cupo['bloque_desde'], False)} → {fecha_es(cupo['bloque_hasta'], False)} ({cupo['periodo_dias']} días) · {numero_es(pct*100, 0)}% usado")
            st.caption(f"Vehículo de referencia: {cupo['placa_referencia']} · {cupo['tipo_vehiculo']} · {cupo['tipo_servicio']}")
        bid = res.get("bidon")
        if bid:
            st.caption(f"**Bidón** (venta en recipiente, sin vehículo): restante {numero_es(bid['restante'], 1)} de {numero_es(bid['tope'], 1)} L en el bloque; subvencionado restante {numero_es(bid['subvencionado_restante'], 1)} L.")

with st.container(border=True):
    st.subheader("Vehículos de la persona", icon=":material/directions_car:")
    veh = res["vehiculos"]
    if veh is None or veh.empty:
        st.caption("Sin vehículos a nombre de esta persona.")
    else:
        tabla(veh, column_config={"CAPACIDAD_TANQUE": "Tanque",
                                         "ES_REFERENCIA": st.column_config.CheckboxColumn("Referencia")},
                     hide_index=True, alt="Vehículos de la persona")

hist = res["historial"]
c_h, c_g = st.columns([1.3, 1.2])
with c_h:
    with st.container(border=True):
        st.subheader("Historial de compras", icon=":material/receipt_long:")
        if hist is None or hist.empty:
            st.caption("Sin compras registradas.")
        else:
            cols = [c for c in ["FECHA_HORA", "ESTACION", "CANTIDAD", "TIPO_PRECIO", "MONTO_TOTAL"] if c in hist.columns]
            tabla(hist[cols], column_config={
                "FECHA_HORA": "Fecha",
                "CANTIDAD": "Cantidad",
                "MONTO_TOTAL": "Monto",
            }, hide_index=True, alt="Historial de compras")
with c_g:
    with st.container(border=True):
        st.subheader("Consumo diario", icon=":material/show_chart:")
        if hist is None or hist.empty:
            st.info("Sin consumos.", icon=":material/info:")
        else:
            serie = (hist.assign(DIA=pd.to_datetime(hist["FECHA_HORA"]).dt.strftime("%Y-%m-%d"))
                     .groupby("DIA", as_index=False)["CANTIDAD"].sum().sort_values("DIA"))
            echarts_daily_line(serie, "DIA", "CANTIDAD", "Consumo", "Consumo diario de la persona", height=260)
