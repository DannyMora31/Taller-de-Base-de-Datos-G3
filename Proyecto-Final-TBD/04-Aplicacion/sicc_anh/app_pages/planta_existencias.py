"""Existencias de la planta - RESP_DESPACHO (consulta y registro de mediciones)."""

from __future__ import annotations

import streamlit as st

from core.db import DataService
from core.ui import mostrar_flash, numero_es, render_page_header, require_role, resultado, tabla

user = require_role(["RESP_DESPACHO"])
svc = DataService()

plantas = svc.listar("PLANTAS")
if plantas.empty:
    st.error("Su usuario no tiene una planta asignada.", icon=":material/error:")
    st.stop()
planta = plantas.iloc[0]
render_page_header("Existencias de mi planta", f"{planta['NOMBRE']} · capacidad {numero_es(planta['CAPACIDAD_MAXIMA'], 0)}", icon=":material/inventory_2:")
mostrar_flash("fx_planta_existencias")

ex = svc.listar("EXISTENCIAS_PLANTA")
with st.container(border=True):
    st.subheader("Última medición por combustible", icon=":material/list:")
    if ex.empty:
        st.caption("Sin mediciones registradas.")
    else:
        tabla(ex[["COMBUSTIBLE", "CANTIDAD_DISPONIBLE", "UNIDAD", "PORCENTAJE", "FECHA_ACTUALIZACION"]], hide_index=True,
                     column_config={"PORCENTAJE": st.column_config.ProgressColumn("% capacidad", min_value=0, max_value=100, format="%.0f%%"),
                                    "FECHA_ACTUALIZACION": "Actualizado"},
                     alt="Existencias de planta")

comb = svc.listar("COMBUSTIBLES")
comb = comb[comb["ESTADO"] == "ACTIVO"].reset_index(drop=True)
with st.container(border=True):
    st.subheader("Registrar medición", icon=":material/add_circle:")
    with st.form("form_exist_planta", clear_on_submit=True):
        i = st.selectbox("Combustible", comb.index.tolist(), format_func=lambda k: f"{comb.loc[k, 'NOMBRE']} ({comb.loc[k, 'UNIDAD']})")
        cant = st.number_input("Cantidad disponible", min_value=0.0, value=0.0, step=1000.0)
        if st.form_submit_button("Guardar medición", type="primary", icon=":material/save:"):
            ok, msg = svc.guardar("EXISTENCIA_PLANTA", "CREAR", {"ID_PLANTA": int(planta["ID_PLANTA"]), "ID_COMBUSTIBLE": int(comb.loc[i, "ID_COMBUSTIBLE"]), "CANTIDAD_DISPONIBLE": float(cant)})
            resultado("fx_planta_existencias", ok, msg)
