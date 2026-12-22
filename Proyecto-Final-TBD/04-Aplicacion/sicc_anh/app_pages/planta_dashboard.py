"""Resumen de la planta - RESP_DESPACHO."""

from __future__ import annotations

from datetime import date, timedelta

import pandas as pd
import streamlit as st

from core.charts import echarts_daily_line, echarts_horizontal_bar
from core.db import DataService
from core.ui import numero_es, render_page_header, require_role, tabla

user = require_role(["RESP_DESPACHO"])
svc = DataService()

pl = svc.listar("PLANTAS")
nombre = str(pl.iloc[0]["NOMBRE"]) if not pl.empty else "Mi planta"
render_page_header(f"Resumen de {nombre}", "Sus despachos y las existencias de su planta.", icon=":material/factory:", show_conn=True)

desp = svc.listar("DESPACHOS", desde=date.today() - timedelta(days=30), hasta=date.today())
exis = svc.listar("EXISTENCIAS_PLANTA")

c = st.columns(3)
c[0].metric("Despachos (30 días)", f"{numero_es(len(desp), 0)}", border=True)
c[1].metric("Volumen despachado", f"{numero_es(desp['CANTIDAD'].sum(), 0)}", border=True)
c[2].metric("Cisternas distintas", f"{numero_es(desp['PLACA_CISTERNA'].nunique(), 0)}", border=True)

g1, g2 = st.columns(2)
with g1:
    with st.container(border=True):
        st.subheader("Volumen despachado por día", icon=":material/show_chart:")
        if desp.empty:
            st.info("Sin despachos.", icon=":material/info:")
        else:
            serie = (desp.assign(DIA=pd.to_datetime(desp["FECHA_HORA"]).dt.strftime("%Y-%m-%d"))
                     .groupby("DIA", as_index=False)["CANTIDAD"].sum().sort_values("DIA"))
            echarts_daily_line(serie, "DIA", "CANTIDAD", "Despachado", "Volumen despachado por día")
with g2:
    with st.container(border=True):
        st.subheader("Destinos principales", icon=":material/ev_station:")
        echarts_horizontal_bar(desp.groupby("ESTACION", as_index=False)["CANTIDAD"].sum(), "ESTACION", "CANTIDAD", "Volumen", "Despachos por estación destino")

with st.container(border=True):
    st.subheader("Existencias de la planta", icon=":material/inventory_2:")
    if exis.empty:
        st.caption("Sin existencias registradas. Use «Existencias de Mi Planta» para registrar una medición.")
    else:
        tabla(exis[["COMBUSTIBLE", "CANTIDAD_DISPONIBLE", "UNIDAD", "PORCENTAJE", "FECHA_ACTUALIZACION"]], hide_index=True,
                     column_config={"PORCENTAJE": st.column_config.ProgressColumn("% capacidad", min_value=0, max_value=100, format="%.0f%%"),
                                    "CANTIDAD_DISPONIBLE": "Disponible"},
                     alt="Existencias de la planta")
