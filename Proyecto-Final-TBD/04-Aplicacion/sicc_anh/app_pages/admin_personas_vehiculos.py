"""Personas, vehículos y registro RUAT - ADMIN_SISTEMA."""

from __future__ import annotations

import streamlit as st

from core.db import DataService
from core.config import GRUPOS_COMBUSTIBLE
from core.ui import aviso, buscador, conteo, filtrar_texto, mostrar_flash, paginate_dataframe, render_page_header, require_role, resultado, tabla

require_role(["ADMIN_SISTEMA"])
svc = DataService()

render_page_header("Personas, vehículos y RUAT", "Alta de ciudadanos, sus vehículos y el registro RUAT (propietario, tanque, combustible).",
                   icon=":material/directions_car:")
mostrar_flash("fx_admin_personas_vehiculos")

personas = svc.listar("PERSONAS")
vehiculos = svc.listar("VEHICULOS")
ruat = svc.listar("RUAT")
tv = svc.listar("TIPOS_VEHICULO")
ts = svc.listar("TIPOS_SERVICIO")
cb = svc.listar("COMBUSTIBLES")
cb = cb[cb["ESTADO"] == "ACTIVO"]
GRUPO_TXT = {"LIQUIDO": "Líquido (gasolina, diésel)", "GAS": "Gas (GNV)"}
# el grupo de combustible de cada RUAT (para filtrar la tabla)
if "GRUPO" not in ruat.columns:
    ruat = ruat.merge(svc.listar("COMBUSTIBLES")[["NOMBRE", "GRUPO"]].rename(columns={"NOMBRE": "COMBUSTIBLE"}), on="COMBUSTIBLE", how="left")

t1, t2, t3 = st.tabs(["Personas", "Vehículos", "RUAT"])

with t1:
    with st.container(border=True):
        f1, f2 = st.columns([3, 1.2])
        with f1:
            q = buscador("Buscar persona", "CI o nombre (ej. 1000001 o Juan Quispe)", key="pe_q")
        est_pe = f2.multiselect("Estado", sorted(personas["ESTADO"].dropna().unique().tolist()), key="pe_est", placeholder="Todos")
    v = filtrar_texto(personas, q, ["CI", "NOMBRE", "APELLIDO", "TELEFONO", "CORREO"])
    if est_pe:
        v = v[v["ESTADO"].isin(est_pe)]
    conteo(len(v), len(personas), "personas")
    tabla(paginate_dataframe(v, "pe", 10), alt="Personas", vacio="No hay personas que coincidan con la búsqueda.")
    with st.expander("Registrar persona", icon=":material/person_add:"):
        with st.form("f_persona", clear_on_submit=True):
            a, b = st.columns(2)
            ci = a.text_input("CI")
            nombre = b.text_input("Nombre")
            apellido = a.text_input("Apellido")
            tel = b.text_input("Teléfono")
            correo = a.text_input("Correo")
            dire = b.text_input("Dirección")
            if st.form_submit_button("Registrar persona", type="primary"):
                ok, msg = svc.guardar("PERSONA", "CREAR", {"CI": ci, "NOMBRE": nombre.strip(), "APELLIDO": apellido.strip(), "TELEFONO": tel, "CORREO": correo, "DIRECCION": dire})
                resultado("fx_admin_personas_vehiculos", ok, msg)
    st.caption("La huella digital se captura con el lector biométrico; esta interfaz no la muestra ni la modifica.")

with t2:
    with st.container(border=True):
        f1, f2, f3 = st.columns([2.6, 1.6, 1.2])
        with f1:
            q_ve = buscador("Buscar vehículo", "Placa, marca, modelo o tipo (ej. 1234ABC, Toyota, taxi)", key="ve_q")
        tipos_ve = f2.multiselect("Tipo de vehículo", sorted(vehiculos["TIPO_VEHICULO"].dropna().unique().tolist()), key="ve_tipo", placeholder="Todos")
        est_ve = f3.multiselect("Estado", sorted(vehiculos["ESTADO"].dropna().unique().tolist()), key="ve_est_f", placeholder="Todos")
    vv = filtrar_texto(vehiculos, q_ve, ["PLACA_VEHICULO", "MARCA", "MODELO", "TIPO_VEHICULO", "CI", "PROPIETARIO"])
    if tipos_ve:
        vv = vv[vv["TIPO_VEHICULO"].isin(tipos_ve)]
    if est_ve:
        vv = vv[vv["ESTADO"].isin(est_ve)]
    conteo(len(vv), len(vehiculos), "vehículos")
    tabla(paginate_dataframe(vv[["PLACA_VEHICULO", "TIPO_VEHICULO", "CI", "PROPIETARIO", "MARCA", "MODELO", "CAPACIDAD_TANQUE", "ESTADO"]], "ve", 10),
          alt="Vehículos", vacio="No hay vehículos que coincidan con la búsqueda.")
    with st.expander("Registrar vehículo", icon=":material/add:"):
        with st.form("f_vehiculo", clear_on_submit=True):
            placa = st.text_input("Placa")
            ci = st.text_input("CI del propietario")
            i = st.selectbox("Tipo de vehículo", tv["ID_TIPO_VEHICULO"].tolist(), format_func=lambda x: str(tv.set_index("ID_TIPO_VEHICULO").loc[x, "NOMBRE"]))
            if st.form_submit_button("Registrar vehículo", type="primary"):
                ok, msg = svc.guardar("VEHICULO", "CREAR", {"PLACA_VEHICULO": placa, "CI": ci.strip(), "ID_TIPO_VEHICULO": int(i)})
                resultado("fx_admin_personas_vehiculos", ok, msg)
    with st.expander("Cambiar estado de un vehículo", icon=":material/toggle_on:"):
        p = st.selectbox("Placa", vehiculos["PLACA_VEHICULO"].tolist(), key="ve_sel")
        e = st.selectbox("Estado", ["ACTIVO", "INACTIVO"], key="ve_est")
        if st.button("Aplicar", key="ve_btn"):
            ok, msg = svc.cambiar_estado("VEHICULO", p, e)
            resultado("fx_admin_personas_vehiculos", ok, msg)

with t3:
    with st.container(border=True):
        q_ru = buscador("Buscar en RUAT", "Placa, propietario o su CI, marca o modelo (ej. 1234ABC, Quispe, Toyota)", key="ru_q",
                        help="RUAT: Registro Único para la Administración Tributaria. Guarda el propietario, el tanque y el combustible del vehículo.")
        f1, f2, f3 = st.columns([1.4, 1.6, 1.6])
        grupo_ru = f1.segmented_control("Grupo de combustible", ["TODOS"] + GRUPOS_COMBUSTIBLE, default="TODOS", key="ru_grupo",
                                        format_func=lambda g: "Todos" if g == "TODOS" else GRUPO_TXT.get(g, g)) or "TODOS"
        serv_ru = f2.multiselect("Tipo de servicio", sorted(ruat["TIPO_SERVICIO"].dropna().unique().tolist()), key="ru_serv", placeholder="Todos")
        comb_opc = ruat if grupo_ru == "TODOS" else ruat[ruat["GRUPO"] == grupo_ru]
        comb_ru = f3.multiselect("Combustible", sorted(comb_opc["COMBUSTIBLE"].dropna().unique().tolist()), key="ru_comb", placeholder="Todos")
    vr = filtrar_texto(ruat, q_ru, ["PLACA_VEHICULO", "PROPIETARIO", "CI_PROPIETARIO", "MARCA", "MODELO", "COLOR", "ANIO"])
    if grupo_ru != "TODOS":
        vr = vr[vr["GRUPO"] == grupo_ru]
    if serv_ru:
        vr = vr[vr["TIPO_SERVICIO"].isin(serv_ru)]
    if comb_ru:
        vr = vr[vr["COMBUSTIBLE"].isin(comb_ru)]
    conteo(len(vr), len(ruat), "registros RUAT")
    tabla(paginate_dataframe(vr[["PLACA_VEHICULO", "MARCA", "MODELO", "ANIO", "CAPACIDAD_TANQUE", "TIPO_SERVICIO", "GRUPO", "COMBUSTIBLE", "CI_PROPIETARIO", "PROPIETARIO"]], "ru", 10),
          alt="Registro RUAT", vacio="No hay registros RUAT que coincidan con la búsqueda y los filtros.")
    sin_ruat = vehiculos[~vehiculos["PLACA_VEHICULO"].isin(ruat["PLACA_VEHICULO"])]
    with st.expander("Registrar RUAT de un vehículo", icon=":material/add:"):
        if sin_ruat.empty:
            st.caption("Todos los vehículos ya tienen registro RUAT.")
        else:
            # El grupo va fuera del formulario para que la lista de combustibles se filtre al cambiarlo.
            grupo_f = st.segmented_control("Grupo de combustible", GRUPOS_COMBUSTIBLE, default="LIQUIDO", key="ru_f_grupo",
                                           format_func=lambda g: GRUPO_TXT.get(g, g),
                                           help="Filtra la lista de combustibles: LIQUIDO (gasolina, diésel) o GAS (GNV).") or "LIQUIDO"
            cb_g = cb[cb["GRUPO"] == grupo_f]
            with st.form("f_ruat", clear_on_submit=True):
                placa = st.selectbox("Vehículo sin RUAT", sin_ruat["PLACA_VEHICULO"].tolist())
                a, b = st.columns(2)
                marca, modelo = a.text_input("Marca"), b.text_input("Modelo")
                anio = a.number_input("Año", min_value=1950, max_value=2030, value=2020)
                tanque = b.number_input("Capacidad del tanque", min_value=1.0, value=45.0,
                                        help="En litros (L) para líquidos o m³ para gas. Una venta mayor que esta capacidad se rechaza.")
                s = a.selectbox("Tipo de servicio", ts["ID_TIPO_SERVICIO"].tolist(), format_func=lambda x: str(ts.set_index("ID_TIPO_SERVICIO").loc[x, "NOMBRE"]))
                c = b.selectbox(f"Combustible ({GRUPO_TXT.get(grupo_f, grupo_f)})", cb_g["ID_COMBUSTIBLE"].tolist(),
                                format_func=lambda x: str(cb_g.set_index("ID_COMBUSTIBLE").loc[x, "NOMBRE"]), placeholder="Elegir…")
                prop = st.text_input("CI del propietario según RUAT")
                if st.form_submit_button("Registrar RUAT", type="primary"):
                    if c is None:
                        ok, msg = False, "No hay combustibles activos en ese grupo."
                    else:
                        ok, msg = svc.guardar("RUAT", "CREAR", {"PLACA_VEHICULO": placa, "MARCA": marca, "MODELO": modelo, "ANIO": int(anio), "CAPACIDAD_TANQUE": float(tanque),
                                                               "ID_TIPO_SERVICIO": int(s), "ID_COMBUSTIBLE": int(c), "CI_PROPIETARIO": prop.strip()})
                    resultado("fx_admin_personas_vehiculos", ok, msg)
