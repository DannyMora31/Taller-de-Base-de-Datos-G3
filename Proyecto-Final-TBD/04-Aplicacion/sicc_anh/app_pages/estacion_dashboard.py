"""Resumen de la estación - ADMIN_ESTACION."""

from __future__ import annotations

from datetime import date, timedelta

import pandas as pd
import streamlit as st

from core.charts import echarts_daily_line, echarts_donut
from core.db import DataService
from core.ui import numero_es, render_page_header, require_role, tabla

user = require_role(["ADMIN_ESTACION"])
svc = DataService()

est = svc.listar("ESTACIONES")
nombre = str(est.iloc[0]["NOMBRE"]) if not est.empty else "Mi estación"
render_page_header(f"Resumen de {nombre}", "Actividad, existencias y alertas de su estación.", icon=":material/ev_station:", show_conn=True)

ventas = svc.listar("VENTAS", desde=date.today() - timedelta(days=14), hasta=date.today())
hoy = ventas[pd.to_datetime(ventas["FECHA_HORA"]).dt.date == date.today()]
alertas = svc.listar("ALERTAS")
exis = svc.listar("EXISTENCIAS_SURTIDOR")
surt = svc.listar("SURTIDORES")

c = st.columns(4)
c[0].metric("Ventas hoy", f"{numero_es(len(hoy), 0)}", border=True)
c[1].metric("Volumen hoy", f"{numero_es(hoy['CANTIDAD'].sum(), 0)}", border=True)
c[2].metric("Surtidores activos", f"{numero_es(int((surt['ESTADO'] == 'ACTIVO').sum()), 0)}", border=True)
c[3].metric("Alertas pendientes", f"{numero_es(int((alertas['ESTADO'] == 'PENDIENTE').sum()), 0)}", border=True)

g1, g2 = st.columns([1.7, 1.0])
with g1:
    with st.container(border=True):
        st.subheader("Volumen diario (14 días)", icon=":material/show_chart:")
        if ventas.empty:
            st.info("Sin ventas.", icon=":material/info:")
        else:
            serie = (ventas.assign(DIA=pd.to_datetime(ventas["FECHA_HORA"]).dt.strftime("%Y-%m-%d"))
                     .groupby("DIA", as_index=False)["CANTIDAD"].sum().sort_values("DIA"))
            echarts_daily_line(serie, "DIA", "CANTIDAD", "Volumen", "Volumen diario de la estación")
with g2:
    with st.container(border=True):
        st.subheader("Por combustible", icon=":material/donut_large:")
        echarts_donut(ventas.groupby("COMBUSTIBLE", as_index=False)["CANTIDAD"].sum(), "COMBUSTIBLE", "CANTIDAD", "Volumen", "Volumen por combustible")

with st.container(border=True):
    st.subheader("Existencias estimadas en tanques", icon=":material/inventory_2:")
    if exis.empty:
        st.caption("Aún no hay mediciones registradas. Registre una en «Existencias de Tanques».")
    else:
        tabla(exis[["SURTIDOR", "COMBUSTIBLE", "CANTIDAD_DISPONIBLE", "UNIDAD", "PORCENTAJE", "FECHA_ACTUALIZACION"]], hide_index=True,
                     column_config={"PORCENTAJE": st.column_config.ProgressColumn("% capacidad", min_value=0, max_value=100, format="%.0f%%"),
                                    "CANTIDAD_DISPONIBLE": "Estimado"},
                     alt="Existencias estimadas")
