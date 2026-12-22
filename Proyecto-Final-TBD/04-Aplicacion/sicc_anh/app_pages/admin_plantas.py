"""Plantas, empresas, conductores y cisternas - ADMIN_SISTEMA."""

from __future__ import annotations

import streamlit as st

from core.config import UNIDADES_CISTERNA
from core.db import DataService
from core.ui import mostrar_flash, render_page_header, require_role, resultado, tabla

require_role(["ADMIN_SISTEMA"])
svc = DataService()

render_page_header("Plantas, cisternas y conductores", "Plantas de almacenamiento y flota de transporte.", icon=":material/factory:")
mostrar_flash("fx_admin_plantas")

plantas = svc.listar("PLANTAS")
empresas = svc.listar("EMPRESAS")
conductores = svc.listar("CONDUCTORES")
cisternas = svc.listar("CISTERNAS")

t1, t2, t3, t4 = st.tabs(["Plantas", "Empresas", "Conductores", "Cisternas"])

with t1:
    tabla(plantas, hide_index=True, alt="Plantas", column_config={"CAPACIDAD_MAXIMA": "Capacidad"})
    with st.expander("Nueva planta", icon=":material/add:"):
        with st.form("f_planta", clear_on_submit=True):
            n = st.text_input("Nombre")
            u = st.text_input("Ubicación")
            c = st.number_input("Capacidad máxima", min_value=1000.0, value=1000000.0, step=10000.0)
            if st.form_submit_button("Crear planta", type="primary"):
                ok, msg = svc.guardar("PLANTA", "CREAR", {"NOMBRE": n.strip(), "UBICACION": u.strip(), "CAPACIDAD_MAXIMA": float(c)})
                resultado("fx_admin_plantas", ok, msg)

with t2:
    tabla(empresas, hide_index=True, alt="Empresas de transporte")
    with st.expander("Nueva empresa", icon=":material/add:"):
        with st.form("f_emp", clear_on_submit=True):
            a, b = st.columns(2)
            n, nit = a.text_input("Nombre"), b.text_input("NIT")
            tel, dire = a.text_input("Teléfono"), b.text_input("Dirección")
            if st.form_submit_button("Crear empresa", type="primary"):
                ok, msg = svc.guardar("EMPRESA", "CREAR", {"NOMBRE": n.strip(), "NIT": nit.strip(), "TELEFONO": tel, "DIRECCION": dire})
                resultado("fx_admin_plantas", ok, msg)

with t3:
    tabla(conductores, hide_index=True, alt="Conductores")
    with st.expander("Nuevo conductor", icon=":material/add:"):
        with st.form("f_cond", clear_on_submit=True):
            ci = st.text_input("CI (la persona debe existir en Personas)")
            lic = st.text_input("Licencia")
            if st.form_submit_button("Crear conductor", type="primary"):
                ok, msg = svc.guardar("CONDUCTOR", "CREAR", {"CI": ci.strip(), "LICENCIA": lic.strip()})
                resultado("fx_admin_plantas", ok, msg)

with t4:
    tabla(cisternas, hide_index=True, alt="Cisternas", column_config={"CAPACIDAD_COMBUSTIBLE": "Capacidad"})
    with st.expander("Nueva cisterna", icon=":material/add:"):
        if empresas.empty or conductores.empty:
            st.caption("Registre primero una empresa y un conductor.")
        else:
            with st.form("f_cis", clear_on_submit=True):
                placa = st.text_input("Placa de cisterna")
                e = st.selectbox("Empresa", empresas["ID_EMPRESA"].tolist(), format_func=lambda x: str(empresas.set_index("ID_EMPRESA").loc[x, "NOMBRE"]))
                d = st.selectbox("Conductor", conductores["ID_CONDUCTOR"].tolist(), format_func=lambda x: str(conductores.set_index("ID_CONDUCTOR").loc[x, "NOMBRE"]))
                cap = st.number_input("Capacidad", min_value=100.0, value=30000.0, step=1000.0)
                un = st.selectbox("Unidad", UNIDADES_CISTERNA)
                if st.form_submit_button("Crear cisterna", type="primary"):
                    ok, msg = svc.guardar("CISTERNA", "CREAR", {"PLACA_CISTERNA": placa, "ID_EMPRESA": int(e), "ID_CONDUCTOR": int(d), "CAPACIDAD_COMBUSTIBLE": float(cap), "UNIDAD_MEDIDA": un})
                    resultado("fx_admin_plantas", ok, msg)
