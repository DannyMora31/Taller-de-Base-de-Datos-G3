"""Cisternas y conductores (solo lectura) - RESP_DESPACHO. Su alta la realiza el Administrador del Sistema."""

from __future__ import annotations

import streamlit as st

from core.db import DataService
from core.ui import render_page_header, require_role, tabla

user = require_role(["RESP_DESPACHO"])
svc = DataService()

render_page_header("Cisternas y conductores", "Flota registrada. Consulta de solo lectura.", icon=":material/speed:")

t1, t2, t3 = st.tabs(["Cisternas", "Conductores", "Empresas"])
with t1:
    tabla(svc.listar("CISTERNAS"), hide_index=True, column_config={"CAPACIDAD_COMBUSTIBLE": "Capacidad"}, alt="Cisternas")
with t2:
    tabla(svc.listar("CONDUCTORES"), hide_index=True, alt="Conductores")
with t3:
    tabla(svc.listar("EMPRESAS"), hide_index=True, alt="Empresas de transporte")
