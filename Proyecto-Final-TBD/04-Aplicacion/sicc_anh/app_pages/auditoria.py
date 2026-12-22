"""Bitácora de auditoría. SUPERVISOR_ANH y AUDITOR (solo lectura)."""

from __future__ import annotations

import pandas as pd
import streamlit as st

from core.db import DataService
from core.ui import csv_download_button, numero_es, paginate_dataframe, render_page_header, require_role, tabla

user = require_role(["SUPERVISOR_ANH", "AUDITOR"])
svc = DataService()

render_page_header(
    "Auditoría del sistema",
    "Registro automático de operaciones (triggers y paquetes). Solo lectura: nadie puede modificarlo desde la interfaz.",
    icon=":material/security:",
)

df = svc.listar("AUDITORIA")
with st.container(border=True):
    f1, f2, f3 = st.columns(3)
    modulos = f1.multiselect("Módulo", sorted(df["MODULO"].dropna().unique().tolist()), key="au_mod", placeholder="Todos")
    acciones = f2.multiselect("Acción", sorted(df["ACCION"].dropna().unique().tolist()), key="au_acc", placeholder="Todas")
    ci = f3.text_input("CI (contiene)", key="au_ci")

v = df
if modulos:
    v = v[v["MODULO"].isin(modulos)]
if acciones:
    v = v[v["ACCION"].isin(acciones)]
if ci.strip():
    v = v[v["CI"].astype(str).str.contains(ci.strip(), na=False)]

m1, m2, m3 = st.columns(3)
m1.metric("Registros", f"{numero_es(len(v), 0)}", border=True)
m2.metric("Módulos", f"{numero_es(v['MODULO'].nunique(), 0)}", border=True)
m3.metric("Rechazos de capacidad", f"{numero_es(int((v['ACCION'] == 'RECHAZO_CAPACIDAD_SURTIDOR').sum()), 0)}", border=True)

cols = ["ID_AUDITORIA", "FECHA_HORA", "MODULO", "ACCION", "ID_REGISTRO_AFECTADO", "CI", "NOMBRE_PERSONA", "IP_ORIGEN"]
pag = paginate_dataframe(v[cols], "au", 15)
tabla(pag, hide_index=True, column_config={
    "FECHA_HORA": "Fecha",
    "ID_REGISTRO_AFECTADO": "Registro", "NOMBRE_PERSONA": "Persona", "IP_ORIGEN": "IP origen",
}, alt="Bitácora de auditoría")
csv_download_button(v[cols], "Exportar CSV", "auditoria.csv", "au_csv")


def _parse_kv(texto: object) -> dict[str, str]:
    if texto is None or (isinstance(texto, float) and pd.isna(texto)) or str(texto) == "":
        return {}
    out: dict[str, str] = {}
    for parte in str(texto).split(";"):
        if "=" in parte:
            k, val = parte.split("=", 1)
            out[k.strip()] = val.strip()
    return out


with st.container(border=True):
    st.subheader("Detalle de un registro", icon=":material/find_in_page:")
    if v.empty:
        st.caption("Sin registros.")
    else:
        con_detalle = v[v["MODULO"].isin(["VENTA", "DESPACHO", "REGLA"])]
        if con_detalle.empty:
            st.caption("Ningún registro del filtro tiene detalle (solo VENTA, DESPACHO y REGLA).")
        else:
            opciones = con_detalle.head(200)["ID_AUDITORIA"].tolist()
            info = con_detalle.set_index("ID_AUDITORIA")
            sel = st.selectbox("Registro", opciones, format_func=lambda i: f"#{i} · {info.loc[i, 'MODULO']} · {info.loc[i, 'ACCION']}", key="au_sel")
            det = svc.listar("AUDITORIA_DETALLE", id_auditoria=int(sel), modulo=str(info.loc[sel, "MODULO"]))
            if det.empty:
                st.caption("Este registro no tiene detalle.")
            else:
                n, a = _parse_kv(det.iloc[0]["DATOS_NUEVOS"]), _parse_kv(det.iloc[0]["DATOS_ANTERIORES"])
                claves = list(dict.fromkeys(list(a) + list(n)))
                tabla(pd.DataFrame({"Campo": claves, "Antes": [a.get(k, "—") for k in claves], "Después": [n.get(k, "—") for k in claves]}),
                             hide_index=True, alt="Detalle de auditoría antes y después")
