"""Mis despachos - RESP_DESPACHO (solo los que él registró)."""

from __future__ import annotations

from datetime import date, timedelta

import streamlit as st

from core.db import DataService
from core.ui import csv_download_button, numero_es, paginate_dataframe, render_page_header, require_role, tabla

user = require_role(["RESP_DESPACHO"])
svc = DataService()

render_page_header("Mis despachos", "Solo se muestran los despachos registrados por usted.", icon=":material/history:")

with st.container(border=True):
    a, b = st.columns(2)
    desde = a.date_input("Desde", value=date.today() - timedelta(days=30), key="ph_desde", format="DD/MM/YYYY")
    hasta = b.date_input("Hasta", value=date.today(), key="ph_hasta", format="DD/MM/YYYY")

df = svc.listar("DESPACHOS", desde=desde, hasta=hasta)
c = st.columns(3)
c[0].metric("Despachos", f"{numero_es(len(df), 0)}", border=True)
c[1].metric("Volumen", f"{numero_es(df['CANTIDAD'].sum(), 0)}", border=True)
c[2].metric("Otros estados", f"{numero_es(int((df["ESTADO"] != "REGISTRADO").sum()), 0)}", border=True)

cols = ["ID_DESPACHO", "FECHA_HORA", "CISTERNA_PLACA", "CONDUCTOR", "SURTIDOR_DESTINO", "COMBUSTIBLE", "CANTIDAD", "UNIDAD", "ESTADO"]
tabla(paginate_dataframe(df[cols], "ph", 15), hide_index=True, column_config={
    "FECHA_HORA": "Fecha",
    "CISTERNA_PLACA": "Cisterna", "SURTIDOR_DESTINO": "Destino", "CANTIDAD": "Cantidad",
}, alt="Historial de despachos")
csv_download_button(df[cols], "Exportar CSV", "mis_despachos.csv", "ph_csv")
