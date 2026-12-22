"""Reportes y exportación CSV. Cada rol solo exporta lo que PKG_API le permite leer."""

from __future__ import annotations

from datetime import date, timedelta

import streamlit as st

from core.config import can_read
from core.db import DataService
from core.ui import GUION, conteo, csv_download_button, render_page_header, require_role, tabla

user = require_role(["ADMIN_SISTEMA", "SUPERVISOR_ANH", "ADMIN_ESTACION", "RESP_DESPACHO", "AUDITOR"])
svc = DataService()
rol = user["ROL"]

render_page_header("Reportes y exportación", "Descargue en CSV los datos a los que su rol tiene acceso.", icon=":material/assessment:")

CATALOGO = [
    ("VENTAS", "Ventas", "ventas", True),
    ("ALERTAS", "Alertas", "alertas", False),
    ("DESPACHOS", "Despachos", "despachos", True),
    ("EXISTENCIAS_SURTIDOR", "Existencias de surtidores", "existencias_surtidores", False),
    ("EXISTENCIAS_PLANTA", "Existencias de plantas", "existencias_plantas", False),
    ("AUDITORIA", "Bitácora de auditoría", "auditoria", False),
]
disponibles = [c for c in CATALOGO if can_read(rol, c[0])]
if not disponibles:
    st.info("Su rol no tiene reportes disponibles.", icon=":material/info:")
    st.stop()

with st.container(border=True):
    nombre = st.selectbox("Reporte", [c[1] for c in disponibles], key="rp_sel")
    ds, _, archivo, con_fechas = next(c for c in disponibles if c[1] == nombre)
    filtros: dict = {}
    if con_fechas:
        a, b = st.columns(2)
        filtros["desde"] = a.date_input("Desde", value=date.today() - timedelta(days=30), key="rp_desde", format="DD/MM/YYYY")
        filtros["hasta"] = b.date_input("Hasta", value=date.today(), key="rp_hasta", format="DD/MM/YYYY")

df = svc.listar(ds, **filtros)
if ds == "VENTAS":   # en bidón, tipo de vehículo y de servicio van vacíos: se muestran y exportan como «—»
    for c in ("TIPO_VEHICULO", "TIPO_SERVICIO", "PLACA"):
        if c in df.columns:
            df[c] = df[c].astype("object").where(df[c].notna(), GUION)
conteo(len(df), nombre="filas")
tabla(df.head(200), hide_index=True, alt="Vista previa del reporte")
st.caption("Vista previa de las primeras 200 filas; el CSV contiene todas.")
csv_download_button(df, "Descargar CSV", f"{archivo}_{date.today():%Y%m%d}.csv", "rp_csv")
