"""Usuarios del sistema - ADMIN_SISTEMA. Cada usuario pertenece a una persona ya registrada (CI)."""

from __future__ import annotations

import streamlit as st

from core.config import ESTADOS_USUARIO, ROLE_ORDER, ROLES
from core.db import DataService
from core.ui import buscador, conteo, filas_seleccionadas, filtrar_texto, flash, mostrar_flash, paginate_dataframe, render_page_header, require_role, tabla

require_role(["ADMIN_SISTEMA"])
svc = DataService()

render_page_header("Usuarios del sistema", "Cuentas, roles y asignación a estación o planta. La contraseña se guarda con hash y sal en la base de datos.",
                   icon=":material/group:")

usuarios = svc.listar("USUARIOS")
estaciones = svc.listar("ESTACIONES")
plantas = svc.listar("PLANTAS")


@st.dialog("Nuevo usuario")
def dlg_nuevo() -> None:
    # Sin st.form: asi los campos de Estacion y Planta reaccionan al rol elegido.
    ci = st.text_input("CI de la persona (debe existir en Personas)", key="nu_ci")
    user = st.text_input("Nombre de usuario", placeholder="Ej. cajero_elprado", key="nu_user")
    clave = st.text_input("Contraseña inicial (mínimo 8 caracteres)", type="password", key="nu_clave",
                          help="Debe tener al menos 8 caracteres.")
    if clave and len(clave) < 8:
        st.caption(f":material/info: La contraseña tiene {len(clave)} caracteres; necesita al menos 8.")
    rol = st.selectbox("Rol", ROLE_ORDER, format_func=lambda r: ROLES[r].label, key="nu_rol")

    pide_est = rol in ("CAJERO", "ADMIN_ESTACION")
    pide_pl = rol == "RESP_DESPACHO"
    id_est = st.selectbox(
        "Estación (solo CAJERO / ADMIN_ESTACION)", [None] + estaciones["ID_ESTACION"].tolist(), key="nu_est",
        disabled=not pide_est,
        format_func=lambda x: "— Ninguna —" if x is None else str(estaciones.set_index("ID_ESTACION").loc[x, "NOMBRE"]))
    id_pl = st.selectbox(
        "Planta (solo RESP_DESPACHO)", [None] + plantas["ID_PLANTA"].tolist(), key="nu_pl",
        disabled=not pide_pl,
        format_func=lambda x: "— Ninguna —" if x is None else str(plantas.set_index("ID_PLANTA").loc[x, "NOMBRE"]))
    if not pide_est and not pide_pl:
        st.caption("Este rol no necesita estación ni planta.")

    if st.button("Crear usuario", type="primary", width="stretch", key="nu_crear"):
        if not pide_est:
            id_est = None
        if not pide_pl:
            id_pl = None
        if len(clave) < 8:
            st.error("La contraseña debe tener al menos 8 caracteres.", icon=":material/error:")
        elif pide_est and id_est is None:
            st.error("Elija la estación para este rol.", icon=":material/error:")
        elif pide_pl and id_pl is None:
            st.error("Elija la planta para este rol.", icon=":material/error:")
        else:
            ok, msg = svc.guardar("USUARIO", "CREAR", {"CI": ci.strip(), "NOMBRE_USUARIO": user.strip(), "CLAVE": clave,
                                                      "ROL": rol, "ID_ESTACION": id_est, "ID_PLANTA": id_pl})
            if ok:
                flash("u", ok, msg)
                st.rerun()
            st.error(msg, icon=":material/error:")


if st.button("Nuevo usuario", icon=":material/person_add:", type="primary", key="u_new"):
    dlg_nuevo()

mostrar_flash("u")

with st.container(border=True):
    q = buscador("Buscar usuario", "Nombre de usuario, nombre completo o CI", key="u_q")
    c1, c2 = st.columns(2)
    f_rol = c1.multiselect("Rol", ROLE_ORDER, key="u_f_rol", placeholder="Todos", format_func=lambda r: ROLES[r].label)
    f_est = c2.multiselect("Estado", ESTADOS_USUARIO, key="u_f_est", placeholder="Todos")
v = filtrar_texto(usuarios, q, ["NOMBRE_USUARIO", "NOMBRE_COMPLETO", "CI"])
if f_rol:
    v = v[v["ROL"].isin(f_rol)]
if f_est:
    v = v[v["ESTADO"].isin(f_est)]

conteo(len(v), len(usuarios), "usuarios")
pag = paginate_dataframe(v.reset_index(drop=True), "u", 10)
cols = ["ID_USUARIO", "NOMBRE_USUARIO", "NOMBRE_COMPLETO", "CI", "ROL", "ASIGNACION", "ESTADO", "INTENTOS_FALLIDOS", "FECHA_ULTIMO_ACCESO"]
if not pag.empty:
    st.caption("Marque la casilla de un usuario para cambiar su estado o su contraseña.")
ev = tabla(pag[cols] if not pag.empty else pag, alt="Usuarios del sistema", seleccion="single-row",
           key=f"u_tabla_{st.session_state.get('u_ver', 0)}", vacio="No hay usuarios que coincidan con la búsqueda.")
marcadas = filas_seleccionadas(ev, pag)


def _listo(ok: bool, msg: str) -> None:
    flash("u", ok, msg)
    if ok:   # datos cambiados: tabla nueva sin selección
        st.session_state["u_ver"] = st.session_state.get("u_ver", 0) + 1
    st.rerun()


with st.container(border=True):
    st.subheader("Modificar usuario seleccionado", icon=":material/edit:")
    if marcadas.empty:
        st.caption("Ningún usuario seleccionado. Marque una fila en la tabla.")
    else:
        fila = marcadas.iloc[0]
        sel = int(fila["ID_USUARIO"])
        st.markdown(f"**{fila['NOMBRE_USUARIO']}** · {fila['NOMBRE_COMPLETO']} · {ROLES[fila['ROL']].label if fila['ROL'] in ROLES else fila['ROL']} · "
                    f"estado actual **{fila['ESTADO']}**")
        a, b = st.columns(2)
        with a:
            otros = [e for e in ESTADOS_USUARIO if e != fila["ESTADO"]] or ESTADOS_USUARIO
            nuevo = st.selectbox("Nuevo estado", otros, key=f"u_estado_{sel}",
                                 help="BLOQUEADO: la base de datos bloquea la cuenta tras 5 intentos fallidos. ACTIVO reinicia los intentos.")
            if st.button("Aplicar estado", icon=":material/check:", key="u_btn_estado"):
                ok, msg = svc.cambiar_estado("USUARIO", sel, nuevo)
                _listo(ok, msg)
        with b:
            clave = st.text_input("Nueva contraseña", type="password", key=f"u_newpass_{sel}", help="Mínimo 8 caracteres")
            if st.button("Cambiar contraseña", icon=":material/key:", key="u_btn_pass"):
                datos = {"ROL": fila["ROL"], "CLAVE": clave,
                         "ID_ESTACION": None if str(fila["ID_ESTACION"]) in ("nan", "None", "<NA>") else int(fila["ID_ESTACION"]),
                         "ID_PLANTA": None if str(fila["ID_PLANTA"]) in ("nan", "None", "<NA>") else int(fila["ID_PLANTA"])}
                if len(clave) < 8:
                    st.error("La contraseña debe tener al menos 8 caracteres.", icon=":material/error:")
                else:
                    ok, msg = svc.guardar("USUARIO", "ACTUALIZAR", datos, sel)
                    _listo(ok, "Contraseña actualizada." if ok else msg)
