"""Estaciones de servicio (alta y estado) y panel nacional de surtidores y dispensadores (búsqueda y CRUD) - ADMIN_SISTEMA."""

from __future__ import annotations

import streamlit as st

from core.config import DEPARTAMENTOS_BOLIVIA, ESTADOS_GENERALES
from core.db import DataService
from core.infra_panel import render_infra_panel
from core.ui import mostrar_flash, numero_es, render_page_header, require_role, resultado, tabla

user = require_role(["ADMIN_SISTEMA"])
svc = DataService()

render_page_header("Estaciones y surtidores", "Alta de estaciones y gestión nacional de surtidores y dispensadores (cada Administrador de Estación gestiona los de la suya).", icon=":material/ev_station:")
mostrar_flash("fx_admin_estaciones")

est = svc.listar("ESTACIONES")
surt = svc.listar("SURTIDORES")
disp = svc.listar("DISPENSADORES")

c = st.columns(3)
c[0].metric("Estaciones", f"{numero_es(len(est), 0)}", border=True)
c[1].metric("Surtidores", f"{numero_es(len(surt), 0)}", border=True)
c[2].metric("Dispensadores", f"{numero_es(len(disp), 0)}", border=True)

t1, t2 = st.tabs(["Estaciones", "Surtidores y dispensadores"])
with t1:
    tabla(est[["ID_ESTACION", "NOMBRE", "CIUDAD", "DEPARTAMENTO", "DIRECCION", "ESTADO"]], hide_index=True, alt="Estaciones")
    with st.expander("Nueva estación", icon=":material/add:"):
        with st.form("f_est", clear_on_submit=True):
            a, b = st.columns(2)
            nombre = a.text_input("Nombre")
            ciudad = b.text_input("Ciudad")
            dep = a.selectbox("Departamento", DEPARTAMENTOS_BOLIVIA)
            dire = b.text_input("Dirección")
            if st.form_submit_button("Crear estación", type="primary"):
                ok, msg = svc.guardar("ESTACION", "CREAR", {"NOMBRE": nombre.strip(), "CIUDAD": ciudad.strip(), "DEPARTAMENTO": dep, "DIRECCION": dire.strip()})
                resultado("fx_admin_estaciones", ok, msg)
    with st.expander("Cambiar estado de una estación", icon=":material/toggle_on:"):
        info = est.set_index("ID_ESTACION")
        sel = st.selectbox("Estación", est["ID_ESTACION"].tolist(), format_func=lambda i: str(info.loc[i, "NOMBRE"]), key="es_sel")
        nuevo = st.selectbox("Estado", ESTADOS_GENERALES, key="es_est")
        if st.button("Aplicar", key="es_btn"):
            ok, msg = svc.cambiar_estado("ESTACION", int(sel), nuevo)
            resultado("fx_admin_estaciones", ok, msg)
with t2:
    render_infra_panel(svc, user, key="ad_inf")
