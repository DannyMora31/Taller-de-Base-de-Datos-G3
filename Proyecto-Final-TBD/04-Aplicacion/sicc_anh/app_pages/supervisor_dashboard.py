"""Dashboard nacional - SUPERVISOR_ANH."""

from __future__ import annotations

from datetime import date, timedelta

import pandas as pd
import streamlit as st

from core.charts import COLOR_INTERNACIONAL, COLOR_SUBVENCIONADO, echarts_daily_line, echarts_donut, echarts_horizontal_bar, echarts_stacked_bar
from core.db import DataService
from core.ui import numero_es, render_page_header, require_role, tabla

user = require_role(["SUPERVISOR_ANH"])
svc = DataService()

render_page_header("Dashboard nacional", "Fiscalización del abastecimiento de combustibles en todo el país.", icon=":material/analytics:", show_conn=True)

dias = st.segmented_control("Periodo", [7, 15, 30], default=15, format_func=lambda d: f"Últimos {d} días", key="sv_dias") or 15
ventas = svc.listar("VENTAS", desde=date.today() - timedelta(days=dias - 1), hasta=date.today())
alertas = svc.listar("ALERTAS")
despachos = svc.listar("DESPACHOS", desde=date.today() - timedelta(days=dias - 1), hasta=date.today())
ex_pl = svc.listar("EXISTENCIAS_PLANTA")

vol = float(ventas["CANTIDAD"].sum())
subv = float(ventas.loc[ventas["TIPO_PRECIO"] == "SUBVENCIONADO", "CANTIDAD"].sum())
c = st.columns(5)
c[0].metric("Ventas", f"{numero_es(len(ventas), 0)}", border=True)
c[1].metric("Volumen", f"{numero_es(vol, 0)}", border=True)
c[2].metric("% subvencionado", f"{numero_es((subv / vol * 100 if vol else 0), 1)}%", border=True)
c[3].metric("Despachos", f"{numero_es(len(despachos), 0)}", border=True)
c[4].metric("Alertas pendientes", f"{numero_es(int((alertas['ESTADO'] == 'PENDIENTE').sum()), 0)}", border=True)

g1, g2 = st.columns([1.7, 1.0])
with g1:
    with st.container(border=True):
        st.subheader("Volumen diario", icon=":material/show_chart:")
        if ventas.empty:
            st.info("Sin ventas.", icon=":material/info:")
        else:
            serie = (ventas.assign(DIA=pd.to_datetime(ventas["FECHA_HORA"]).dt.strftime("%Y-%m-%d"))
                     .groupby("DIA", as_index=False)["CANTIDAD"].sum().sort_values("DIA"))
            echarts_daily_line(serie, "DIA", "CANTIDAD", "Volumen", "Volumen diario nacional")
with g2:
    with st.container(border=True):
        st.subheader("Alertas por tipo", icon=":material/warning:")
        at = alertas.groupby("TIPO_ALERTA", as_index=False).size().rename(columns={"size": "TOTAL"})
        echarts_donut(at, "TIPO_ALERTA", "TOTAL", "Alertas", "Alertas por tipo")

g3, g4 = st.columns(2)
with g3:
    with st.container(border=True):
        st.subheader("Volumen por departamento", icon=":material/map:")
        pv = ventas.pivot_table(index="DEPARTAMENTO", columns="TIPO_PRECIO", values="CANTIDAD", aggfunc="sum", fill_value=0).reset_index()
        for col in ("SUBVENCIONADO", "INTERNACIONAL"):
            if col not in pv:
                pv[col] = 0.0
        echarts_stacked_bar(pv, "DEPARTAMENTO", [("SUBVENCIONADO", "Subvencionado", COLOR_SUBVENCIONADO), ("INTERNACIONAL", "Internacional", COLOR_INTERNACIONAL)], "Volumen por departamento")
with g4:
    with st.container(border=True):
        st.subheader("Reincidencia de alertas por persona", icon=":material/person_alert:")
        con_ci = alertas.dropna(subset=["CI"])
        top = con_ci.groupby("CI", as_index=False).size().rename(columns={"size": "ALERTAS"}).sort_values("ALERTAS", ascending=False).head(8)
        echarts_horizontal_bar(top, "CI", "ALERTAS", "Alertas", "Personas con más alertas", color="#C62828")

with st.container(border=True):
    st.subheader("Existencias en plantas", icon=":material/inventory_2:")
    if ex_pl.empty:
        st.caption("Sin existencias registradas en plantas.")
    else:
        tabla(ex_pl[["PLANTA", "COMBUSTIBLE", "CANTIDAD_DISPONIBLE", "UNIDAD", "PORCENTAJE", "FECHA_ACTUALIZACION"]], hide_index=True,
                     column_config={"PORCENTAJE": st.column_config.ProgressColumn("% capacidad", min_value=0, max_value=100, format="%.0f%%"),
                                    "CANTIDAD_DISPONIBLE": "Disponible"},
                     alt="Existencias por planta")
