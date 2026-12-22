"""Existencias de tanques de la estación - ADMIN_ESTACION (consulta y registro de mediciones)."""

from __future__ import annotations

import streamlit as st

from core.db import DataService
from core.ui import mostrar_flash, render_page_header, require_role, resultado, tabla

user = require_role(["ADMIN_ESTACION"])
svc = DataService()

render_page_header("Existencias de tanques", "El saldo mostrado es la última medición más los despachos recibidos menos las ventas posteriores.", icon=":material/inventory_2:")
mostrar_flash("fx_estacion_existencias")

ex = svc.listar("EXISTENCIAS_SURTIDOR")
with st.container(border=True):
    st.subheader("Existencias estimadas", icon=":material/list:")
    if ex.empty:
        st.caption("Sin mediciones registradas.")
    else:
        tabla(ex[["SURTIDOR", "COMBUSTIBLE", "CANTIDAD_MEDIDA", "CANTIDAD_DISPONIBLE", "UNIDAD", "PORCENTAJE", "FECHA_ACTUALIZACION"]], hide_index=True,
                     column_config={"CANTIDAD_MEDIDA": "Última medición",
                                    "CANTIDAD_DISPONIBLE": "Estimado",
                                    "PORCENTAJE": st.column_config.ProgressColumn("% capacidad", min_value=0, max_value=100, format="%.0f%%"),
                                    "FECHA_ACTUALIZACION": "Medido el"},
                     alt="Existencias estimadas")

disp = svc.listar("DISPENSADORES")
pares = disp[["ID_SURTIDOR", "SURTIDOR", "ID_COMBUSTIBLE", "COMBUSTIBLE", "UNIDAD"]].drop_duplicates().reset_index(drop=True)
with st.container(border=True):
    st.subheader("Registrar medición de tanque", icon=":material/add_circle:")
    if pares.empty:
        st.caption("No hay dispensadores en su estación.")
    else:
        with st.form("form_exist_surt", clear_on_submit=True):
            i = st.selectbox("Tanque (surtidor · combustible)", pares.index.tolist(), format_func=lambda k: f"{pares.loc[k, 'SURTIDOR']} · {pares.loc[k, 'COMBUSTIBLE']} ({pares.loc[k, 'UNIDAD']})")
            cant = st.number_input("Cantidad medida", min_value=0.0, value=0.0, step=100.0)
            if st.form_submit_button("Guardar medición", type="primary", icon=":material/save:"):
                ok, msg = svc.guardar("EXISTENCIA_SURTIDOR", "CREAR", {"ID_SURTIDOR": int(pares.loc[i, "ID_SURTIDOR"]), "ID_COMBUSTIBLE": int(pares.loc[i, "ID_COMBUSTIBLE"]), "CANTIDAD_DISPONIBLE": float(cant)})
                resultado("fx_estacion_existencias", ok, msg)
