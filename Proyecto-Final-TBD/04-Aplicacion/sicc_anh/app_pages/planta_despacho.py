"""Registrar despacho desde la planta - RESP_DESPACHO.

La validación (cisterna, capacidad del surtidor destino, auditoría) la hace PKG_API.registrar_despacho ->
PKG_OPERACIONES.registrar_despacho.
"""

from __future__ import annotations

import streamlit as st

from core.db import DataService
from core.ui import aviso, numero_es, render_page_header, require_role

user = require_role(["RESP_DESPACHO"])
svc = DataService()

plantas = svc.listar("PLANTAS")
if plantas.empty:
    st.error("Su usuario no tiene una planta asignada.", icon=":material/error:")
    st.stop()
planta = plantas.iloc[0]

render_page_header("Registrar despacho", f"Planta {planta['NOMBRE']} · Responsable: {user['NOMBRE_USUARIO']}", icon=":material/local_shipping:")

cist = svc.listar("CISTERNAS")
cist = cist[cist["ESTADO"] == "ACTIVO"].reset_index(drop=True)
surt = svc.listar("SURTIDORES")
surt = surt[surt["ESTADO"] == "ACTIVO"].reset_index(drop=True)
disp = svc.listar("DISPENSADORES")
comb = svc.listar("COMBUSTIBLES")

@st.dialog("Confirmar despacho")
def _confirmar_despacho(args: dict, resumen: dict) -> None:
    st.markdown("\n".join(f"- **{k}:** {v}" for k, v in resumen.items()))
    st.caption("La base de datos valida la cisterna y la capacidad del surtidor destino.")
    a, b = st.columns(2)
    if a.button("Cancelar", width="stretch", key="dp_conf_no"):
        st.rerun()
    if b.button("Confirmar y registrar", type="primary", icon=":material/check:", width="stretch", key="dp_conf_si"):
        with st.spinner("Registrando el despacho…"):
            r = svc.registrar_despacho(**args)
        ok = r["estado"] == "OK"
        st.session_state["dp_flash"] = (ok, f"Despacho N.º {r['id_despacho']} registrado." if ok else r["mensaje"])
        st.rerun()


with st.container(border=True):
    st.subheader("Datos del despacho", icon=":material/local_shipping:")
    por_ducto = st.checkbox("Sin cisterna (por ducto, solo GNV)", key="dp_ducto")
    if por_ducto:
        placa = None
        st.caption("El gas natural puede enviarse por ducto; los líquidos siempre requieren cisterna.")
    else:
        i = st.selectbox("Cisterna", cist.index.tolist(), key="dp_cist",
                         format_func=lambda k: f"{cist.loc[k, 'PLACA_CISTERNA']} · {cist.loc[k, 'EMPRESA']} · {numero_es(cist.loc[k, 'CAPACIDAD_COMBUSTIBLE'], 0)} {cist.loc[k, 'UNIDAD_MEDIDA']}")
        placa = str(cist.loc[i, "PLACA_CISTERNA"])
        st.caption(f"Conductor: {cist.loc[i, 'CONDUCTOR']} · Licencia {cist.loc[i, 'LICENCIA']}")
    j = st.selectbox("Surtidor destino", surt.index.tolist(), key="dp_surt",
                     format_func=lambda k: f"{surt.loc[k, 'ESTACION']} · {surt.loc[k, 'CODIGO']}")
    id_surt = int(surt.loc[j, "ID_SURTIDOR"])
    comb_surt = disp[disp["ID_SURTIDOR"] == id_surt][["ID_COMBUSTIBLE", "COMBUSTIBLE", "UNIDAD"]].drop_duplicates().reset_index(drop=True)
    if comb_surt.empty:
        st.warning("El surtidor elegido no tiene dispensadores.", icon=":material/warning:")
        st.stop()
    k = st.selectbox("Combustible", comb_surt.index.tolist(), format_func=lambda x: str(comb_surt.loc[x, "COMBUSTIBLE"]), key="dp_comb")
    unidad = str(comb_surt.loc[k, "UNIDAD"])
    cantidad = st.number_input(f"Cantidad ({unidad})", min_value=1.0, max_value=100000.0, value=5000.0, step=500.0, key="dp_cant")
    if st.button("Registrar despacho", type="primary", icon=":material/check_circle:", width="stretch", key="dp_btn"):
        _confirmar_despacho({
            "id_planta": int(planta["ID_PLANTA"]), "placa_cisterna": placa, "id_surtidor": id_surt,
            "id_combustible": int(comb_surt.loc[k, "ID_COMBUSTIBLE"]), "cantidad": float(cantidad),
        }, {
            "Planta": str(planta["NOMBRE"]), "Cisterna": placa or "— (por ducto)",
            "Surtidor destino": f"{surt.loc[j, 'ESTACION']} · {surt.loc[j, 'CODIGO']}",
            "Combustible": str(comb_surt.loc[k, "COMBUSTIBLE"]), "Cantidad": f"{numero_es(float(cantidad), 0)} {unidad}",
        })

m = st.session_state.pop("dp_flash", None)
if m:
    aviso(*m)
