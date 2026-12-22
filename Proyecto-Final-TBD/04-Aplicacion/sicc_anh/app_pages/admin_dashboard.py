"""Dashboard gerencial - ADMIN_SISTEMA (sin auditoría ni operaciones)."""

from __future__ import annotations

from datetime import date, timedelta

import pandas as pd
import streamlit as st

from core.charts import echarts_daily_line, echarts_donut, echarts_horizontal_bar
from core.db import DataService
from core.ui import numero_es, render_page_header, require_role

user = require_role(["ADMIN_SISTEMA"])
svc = DataService()

render_page_header("Dashboard gerencial", "Estado general del sistema de control de combustibles.", icon=":material/dashboard:", show_conn=True)

dias = st.segmented_control("Periodo", [7, 15, 30], default=30, format_func=lambda d: f"Últimos {d} días", key="ad_dias") or 30
ventas = svc.listar("VENTAS", desde=date.today() - timedelta(days=dias - 1), hasta=date.today())
alertas = svc.listar("ALERTAS")
usuarios = svc.listar("USUARIOS")
personas = svc.listar("PERSONAS")
vehiculos = svc.listar("VEHICULOS")
estaciones = svc.listar("ESTACIONES")

c = st.columns(4)
c[0].metric("Ventas del periodo", f"{numero_es(len(ventas), 0)}", border=True)
c[1].metric("Volumen", f"{numero_es(ventas['CANTIDAD'].sum(), 0)}", border=True)
c[2].metric("Monto", f"Bs {numero_es(ventas['MONTO_TOTAL'].sum(), 0)}", border=True)
c[3].metric("Alertas pendientes", f"{numero_es(int((alertas['ESTADO'] == 'PENDIENTE').sum()), 0)}", border=True)
c = st.columns(4)
c[0].metric("Personas", f"{numero_es(len(personas), 0)}", border=True)
c[1].metric("Vehículos", f"{numero_es(len(vehiculos), 0)}", border=True)
c[2].metric("Estaciones", f"{numero_es(len(estaciones), 0)}", border=True)
c[3].metric("Usuarios activos", f"{numero_es(int((usuarios['ESTADO'] == 'ACTIVO').sum()), 0)}", border=True)

g1, g2 = st.columns([1.7, 1.0])
with g1:
    with st.container(border=True):
        st.subheader("Volumen diario vendido", icon=":material/show_chart:")
        if ventas.empty:
            st.info("Sin ventas en el periodo.", icon=":material/info:")
        else:
            serie = (ventas.assign(DIA=pd.to_datetime(ventas["FECHA_HORA"]).dt.strftime("%Y-%m-%d"))
                     .groupby("DIA", as_index=False)["CANTIDAD"].sum().sort_values("DIA"))
            echarts_daily_line(serie, "DIA", "CANTIDAD", "Volumen", "Volumen diario vendido")
with g2:
    with st.container(border=True):
        st.subheader("Tipo de precio", icon=":material/donut_large:")
        tp = ventas.groupby("TIPO_PRECIO", as_index=False)["CANTIDAD"].sum()
        echarts_donut(tp, "TIPO_PRECIO", "CANTIDAD", "Volumen", "Volumen por tipo de precio")

g3, g4 = st.columns(2)
with g3:
    with st.container(border=True):
        st.subheader("Ventas por estación", icon=":material/ev_station:")
        por_e = ventas.groupby("ESTACION", as_index=False)["CANTIDAD"].sum()
        echarts_horizontal_bar(por_e, "ESTACION", "CANTIDAD", "Volumen", "Volumen por estación")
with g4:
    with st.container(border=True):
        st.subheader("Usuarios por rol", icon=":material/group:")
        por_r = usuarios.groupby("ROL", as_index=False).size().rename(columns={"size": "TOTAL"})
        echarts_horizontal_bar(por_r, "ROL", "TOTAL", "Usuarios", "Usuarios por rol", color="#0B192C")
