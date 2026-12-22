"""Consulta de ventas. SUPERVISOR_ANH (todo), ADMIN_ESTACION (su estación, CI enmascarado), CAJERO (solo las suyas).

El alcance y el enmascarado del CI los aplica PKG_API.listar en la base de datos.
"""

from __future__ import annotations

from datetime import date, timedelta

import streamlit as st

from core.db import DataService
from core.ui import (GUION, bs, buscador, conteo, csv_download_button, filtrar_texto, numero_es,
                     paginate_dataframe, render_page_header, require_role, tabla)

user = require_role(["SUPERVISOR_ANH", "ADMIN_ESTACION", "CAJERO", "ADMIN_SISTEMA"])
svc = DataService()
rol = user["ROL"]

titulo = {"CAJERO": "Mis ventas", "ADMIN_ESTACION": "Historial de ventas de mi estación"}.get(rol, "Consulta de ventas")
sub = {"CAJERO": "Solo se muestran las ventas registradas por usted.",
       "ADMIN_ESTACION": "Ventas de su estación. El CI del comprador se muestra enmascarado."}.get(rol, "Ventas de todo el país con filtros.")
render_page_header(titulo, sub, icon=":material/receipt_long:")

with st.container(border=True):
    q = buscador("Buscar venta", "Placa, CI del comprador" + ("" if rol == "CAJERO" else " o usuario") + " (ej. 1234ABC)", key="cv_q")
    f1, f2, f3 = st.columns(3)
    desde = f1.date_input("Desde", value=date.today() - timedelta(days=7), key="cv_desde", format="DD/MM/YYYY")
    hasta = f2.date_input("Hasta", value=date.today(), key="cv_hasta", format="DD/MM/YYYY")
    tipo = f3.segmented_control("Tipo de precio", ["TODOS", "SUBVENCIONADO", "INTERNACIONAL"], default="TODOS", key="cv_tipo",
                                format_func=lambda t: {"TODOS": "Todos", "SUBVENCIONADO": "Subvencionado", "INTERNACIONAL": "Internacional"}[t]) or "TODOS"

df = svc.listar("VENTAS", desde=desde, hasta=hasta)
total_periodo = len(df)
if tipo != "TODOS":
    df = df[df["TIPO_PRECIO"] == tipo]

if rol in ("SUPERVISOR_ANH", "ADMIN_SISTEMA"):
    with st.container(border=True):
        g1, g2 = st.columns(2)
        ests = sorted(df["ESTACION"].dropna().unique().tolist())
        sel_e = g1.multiselect("Estación", ests, key="cv_est", placeholder="Todas")
        combs = sorted(df["COMBUSTIBLE"].dropna().unique().tolist())
        sel_c = g2.multiselect("Combustible", combs, key="cv_comb", placeholder="Todos")
    if sel_e:
        df = df[df["ESTACION"].isin(sel_e)]
    if sel_c:
        df = df[df["COMBUSTIBLE"].isin(sel_c)]

df = filtrar_texto(df, q, ["PLACA", "CI_COMPRADOR", "USUARIO"])

m1, m2, m3, m4 = st.columns(4)
m1.metric("Ventas", numero_es(len(df), 0), border=True)
m2.metric("Volumen", numero_es(float(df["CANTIDAD"].sum()), 1), border=True)
m3.metric("Monto", bs(float(df["MONTO_TOTAL"].sum())), border=True)
m4.metric("Sin huella", numero_es(int((df["HUELLA_VERIFICADA"] == 0).sum()), 0), border=True,
          help="Ventas sin verificación de huella digital: se cobran a precio internacional.")

cols = ["ID_VENTA", "FECHA_HORA", "ESTACION", "DISPENSADOR_LABEL", "COMBUSTIBLE", "PLACA", "TIPO_VEHICULO", "TIPO_SERVICIO",
        "CI_COMPRADOR", "CANTIDAD", "PRECIO_UNITARIO", "MONTO_TOTAL", "TIPO_PRECIO", "HUELLA_VERIFICADA", "USUARIO"]
if rol == "CAJERO":
    cols = [c for c in cols if c not in ("ESTACION", "USUARIO")]
vista = df[[c for c in cols if c in df.columns]].copy()

conteo(len(vista), total_periodo, "ventas")
pag = paginate_dataframe(vista, "cv", 25)
tabla(pag, alt="Tabla de ventas", vacio="No hay ventas que coincidan con la búsqueda y los filtros.")
st.caption("En las ventas en bidón (sin placa) el tipo de vehículo y el tipo de servicio se muestran como «—».")

exp = vista.copy()
for c in ("TIPO_VEHICULO", "TIPO_SERVICIO", "PLACA"):
    if c in exp.columns:
        exp[c] = exp[c].astype("object").where(exp[c].notna(), GUION)
csv_download_button(exp, "Exportar CSV", f"ventas_{date.today():%Y%m%d}.csv", "cv_csv")
