"""Punto de entrada principal del Sistema Integrado de Control de Combustibles (SICC) - ANH Bolivia."""

from __future__ import annotations

from datetime import datetime
from pathlib import Path

import pandas as pd
import streamlit as st

from core.config import APP_NAME, ROLE_ORDER, ROLES
from core.db import DataService, ensure_demo_ready, reiniciar_demo, test_oracle_connection
from core.demo_engine import ApiError
from core.mock_data import CLAVE_DEMO
from core.ui import aplicar_estilos, render_connection_indicator

BASE_DIR = Path(__file__).parent
ASSETS_DIR = BASE_DIR / "assets"

st.set_page_config(
    page_title=APP_NAME,
    page_icon=":material/local_gas_station:",
    layout="wide",
    initial_sidebar_state="collapsed",
)

# Inicialización única de Session State
aplicar_estilos()

if "auth_user" not in st.session_state:
    st.session_state.auth_user = None
if "login_time" not in st.session_state:
    st.session_state.login_time = ""
if "db_mode" not in st.session_state:
    st.session_state.db_mode = "DEMO"
if "oracle_status_msg" not in st.session_state:
    st.session_state.oracle_status_msg = "Modo Demo Local activo (datos de prueba Bolivia)"

if st.session_state.db_mode == "DEMO":
    ensure_demo_ready()


def _get_assignment_label(user: dict) -> str:
    """Texto de asignación del usuario (estación, planta o cobertura nacional)."""
    svc = DataService()
    if user.get("ROL") in ("ADMIN_ESTACION", "CAJERO") and user.get("ID_ESTACION") is not None:
        est = svc.listar("ESTACIONES")
        m = est[est["ID_ESTACION"] == int(user["ID_ESTACION"])]
        if not m.empty:
            row = m.iloc[0]
            return f"{row['NOMBRE']} ({row['CIUDAD']})"
    if user.get("ROL") == "RESP_DESPACHO" and user.get("ID_PLANTA") is not None:
        pl = svc.listar("PLANTAS")
        m = pl[pl["ID_PLANTA"] == int(user["ID_PLANTA"])]
        if not m.empty:
            row = m.iloc[0]
            return f"{row['NOMBRE']} ({row['UBICACION']})"
    return "Cobertura Nacional · ANH Bolivia"


def _set_authenticated_user(user_obj: dict) -> None:
    st.session_state.auth_user = user_obj
    st.session_state.login_time = datetime.now().strftime("%I:%M:%S %p")


def render_login() -> None:
    """Pantalla de inicio de sesión limpia (sin barra lateral ni menú de usuario)."""
    st.space("small")
    col_brand, col_form = st.columns([1.25, 1.0], gap="large", vertical_alignment="center")

    with col_brand:
        st.image(str(ASSETS_DIR / "anh_logo.svg"), width=260, alt="SICC · Sistema Integrado de Control de Combustibles")
        st.title("Sistema Integrado de Control de Combustibles")
        st.markdown(
            "Plataforma oficial para el control de cupos por persona, precios subvencionados, "
            "despachos desde planta, detección anti-contrabando y auditoría inmutable. Toda la lógica de negocio se ejecuta en Oracle (`PKG_OPERACIONES` y `PKG_API`)."
        )
        st.image(
            str(ASSETS_DIR / "station_banner.svg"),
            width="stretch",
            alt="Ilustración de estación de servicio controlada por ANH Bolivia",
        )
        with st.container(horizontal=True, vertical_alignment="center"):
            render_connection_indicator()
            if st.session_state.db_mode == "ORACLE" and st.button("Volver al Modo Demo", icon=":material/science:", key="btn_back_demo"):
                st.session_state.db_mode = "DEMO"
                st.rerun()
            if st.session_state.db_mode == "DEMO" and st.button("Probar conexión Oracle (AWS)", icon=":material/database:", key="btn_test_oracle"):
                ok, msg = test_oracle_connection()
                st.session_state.oracle_status_msg = msg
                if ok:
                    st.session_state.db_mode = "ORACLE"
                    st.success(msg, icon=":material/check_circle:")
                    st.rerun()
                else:
                    st.session_state.db_mode = "DEMO"
                    st.warning(f"{msg}. Continuando con datos de prueba locales.", icon=":material/warning:")

    with col_form:
        with st.container(border=True):
            st.subheader("Acceso al sistema", icon=":material/login:")
            es_demo = st.session_state.db_mode == "DEMO"
            if es_demo:
                st.caption(f"Modo Demo: use un acceso rápido o ingrese un usuario demo (contraseña de todos: `{CLAVE_DEMO}`).")
            else:
                st.caption("Ingrese sus credenciales. La validación se realiza en Oracle (`PKG_API.iniciar_sesion`).")

            with st.form("login_form"):
                username = st.text_input("Usuario", placeholder="Ej. cajero_lpz", key="login_user")
                password = st.text_input("Contraseña", type="password", placeholder="••••••••", key="login_pass")
                role_opt = st.selectbox(
                    "Rol de acceso",
                    ["AUTO"] + ROLE_ORDER,
                    format_func=lambda r: "Detectar automáticamente" if r == "AUTO" else f"{ROLES[r].label}",
                    key="login_role",
                )
                submitted = st.form_submit_button(
                    "Ingresar al Sistema",
                    type="primary",
                    icon=":material/login:",
                    width="stretch",
                )

            if submitted:
                svc = DataService()
                estado, mensaje, user_obj = svc.authenticate_user(username, password)
                if user_obj and role_opt not in ("AUTO", user_obj["ROL"]):
                    estado, mensaje, user_obj = "CREDENCIALES", "El rol seleccionado no corresponde a este usuario.", None
                if user_obj:
                    _set_authenticated_user(user_obj)
                    st.rerun()
                else:
                    st.error(mensaje, icon=":material/error:")

            if es_demo:
                st.markdown("**Acceso rápido de demostración (6 roles):**")
                demo_cols = st.columns(2)
                svc = DataService()
                for idx, r_code in enumerate(ROLE_ORDER):
                    with demo_cols[idx % 2]:
                        r_info = ROLES[r_code]
                        if st.button(r_info.label, icon=r_info.icon, width="stretch", key=f"quick_{r_code}"):
                            demo_usr = svc.quick_demo_user(r_code)
                            if demo_usr:
                                _set_authenticated_user(demo_usr)
                                st.rerun()
                if st.button("Restablecer datos de demostración", icon=":material/restart_alt:", key="btn_reset_demo", type="tertiary"):
                    reiniciar_demo()
                    st.toast("Datos de demostración regenerados.")
                    st.rerun()


def build_pages_for_role(role: str) -> list[st.Page]:
    """Menú por rol (solo presentación). Los permisos reales los valida PKG_API en la base de datos."""
    if role == "ADMIN_SISTEMA":
        return [
            st.Page("app_pages/admin_dashboard.py", title="Dashboard Gerencial", icon=":material/dashboard:", url_path="admin_dashboard", default=True),
            st.Page("app_pages/admin_usuarios.py", title="Usuarios del Sistema", icon=":material/group:", url_path="admin_usuarios"),
            st.Page("app_pages/admin_personas_vehiculos.py", title="Personas, Vehículos y RUAT", icon=":material/directions_car:", url_path="admin_personas"),
            st.Page("app_pages/admin_reglas.py", title="Reglas y Precios", icon=":material/gavel:", url_path="admin_reglas"),
            st.Page("app_pages/admin_estaciones.py", title="Estaciones y Surtidores", icon=":material/ev_station:", url_path="admin_estaciones"),
            st.Page("app_pages/admin_plantas.py", title="Plantas, Cisternas y Conductores", icon=":material/factory:", url_path="admin_plantas"),
            st.Page("app_pages/reportes.py", title="Reportes y Exportación", icon=":material/assessment:", url_path="reportes"),
        ]
    if role == "SUPERVISOR_ANH":
        return [
            st.Page("app_pages/supervisor_dashboard.py", title="Dashboard Nacional", icon=":material/analytics:", url_path="supervisor_dashboard", default=True),
            st.Page("app_pages/dashboard_gerencial.py", title="Dashboard Gerencial", icon=":material/monitoring:", url_path="dashboard_gerencial"),
            st.Page("app_pages/alertas_fiscalizacion.py", title="Alertas de Fiscalización", icon=":material/warning:", url_path="alertas"),
            st.Page("app_pages/consulta_ventas.py", title="Consulta de Ventas", icon=":material/receipt_long:", url_path="ventas"),
            st.Page("app_pages/consulta_cupos.py", title="Consumos por Persona", icon=":material/person_search:", url_path="consumos"),
            st.Page("app_pages/auditoria.py", title="Auditoría", icon=":material/security:", url_path="auditoria"),
            st.Page("app_pages/reportes.py", title="Reportes y Exportación", icon=":material/assessment:", url_path="reportes"),
        ]
    if role == "ADMIN_ESTACION":
        return [
            st.Page("app_pages/estacion_dashboard.py", title="Resumen de Mi Estación", icon=":material/ev_station:", url_path="estacion_dashboard", default=True),
            st.Page("app_pages/estacion_surtidores.py", title="Surtidores y Dispensadores", icon=":material/local_gas_station:", url_path="estacion_surtidores"),
            st.Page("app_pages/consulta_ventas.py", title="Historial de Ventas", icon=":material/receipt_long:", url_path="ventas"),
            st.Page("app_pages/estacion_existencias.py", title="Existencias de Tanques", icon=":material/inventory_2:", url_path="estacion_existencias"),
            st.Page("app_pages/alertas_fiscalizacion.py", title="Alertas de Mi Estación", icon=":material/warning:", url_path="alertas"),
            st.Page("app_pages/consulta_cupos.py", title="Consulta de Cupo", icon=":material/person_search:", url_path="consumos"),
            st.Page("app_pages/reportes.py", title="Reportes", icon=":material/assessment:", url_path="reportes"),
        ]
    if role == "CAJERO":
        return [
            st.Page("app_pages/cajero_venta.py", title="Registrar Venta", icon=":material/point_of_sale:", url_path="cajero_venta", default=True),
            st.Page("app_pages/consulta_ventas.py", title="Mis Ventas", icon=":material/receipt_long:", url_path="ventas"),
        ]
    if role == "AUDITOR":
        return [
            st.Page("app_pages/auditoria.py", title="Auditoría del Sistema", icon=":material/security:", url_path="auditoria", default=True),
            st.Page("app_pages/reportes.py", title="Reportes de Auditoría", icon=":material/assessment:", url_path="reportes"),
        ]
    # RESP_DESPACHO
    return [
        st.Page("app_pages/planta_dashboard.py", title="Resumen de Mi Planta", icon=":material/factory:", url_path="planta_dashboard", default=True),
        st.Page("app_pages/planta_despacho.py", title="Registrar Despacho", icon=":material/local_shipping:", url_path="planta_despacho"),
        st.Page("app_pages/planta_historial.py", title="Mis Despachos", icon=":material/history:", url_path="planta_historial"),
        st.Page("app_pages/planta_existencias.py", title="Existencias de Mi Planta", icon=":material/inventory_2:", url_path="planta_existencias"),
        st.Page("app_pages/planta_cisternas.py", title="Cisternas y Conductores", icon=":material/speed:", url_path="planta_cisternas"),
        st.Page("app_pages/reportes.py", title="Reportes", icon=":material/assessment:", url_path="reportes"),
    ]


def render_top_chrome(auth_user: dict, pages: list[st.Page], current_page: st.Page) -> None:
    """Encabezado superior institucional y barra de menú horizontal con nombres completos."""
    role_code = str(auth_user["ROL"])
    role_info = ROLES[role_code]
    asignacion = _get_assignment_label(auth_user)
    login_time = st.session_state.get("login_time") or datetime.now().strftime("%I:%M:%S %p")

    with st.container(key="sicc_header"):
        col_logo, col_title, col_session, col_logout = st.columns(
            [1.15, 2.35, 2.15, 0.95],
            vertical_alignment="center",
        )
        with col_logo:
            st.image(str(ASSETS_DIR / "anh_logo.svg"), width=200, alt="SICC")

        with col_title:
            with st.container(horizontal=True, vertical_alignment="center"):
                st.markdown("**SICC — Panel de Control**")
                render_connection_indicator()
            st.caption(f":material/location_on: {asignacion} · {role_info.label}")

        with col_session:
            with st.container(key="sicc_session"):
                st.markdown(
                    f":material/person: **{str(auth_user['NOMBRE_COMPLETO']).upper()}** (`{auth_user['NOMBRE_USUARIO']}`)"
                )
                st.caption(
                    f"ROL: {role_code} · CI: {auth_user['CI']} · Ingreso: {login_time}"
                )

        with col_logout:
            if st.button("Cerrar Sesión", icon=":material/logout:", width="stretch", key="btn_logout"):
                st.session_state.auth_user = None
                st.session_state.login_time = ""
                st.rerun()

    # Menú superior horizontal de navegación (botones completos y legibles)
    with st.container(horizontal=True, key="sicc_nav"):
        for p in pages:
            is_active = p.url_path == current_page.url_path
            if st.button(
                p.title,
                icon=p.icon,
                type="primary" if is_active else "secondary",
                key=f"nav_{p.url_path}",
            ):
                if not is_active:
                    st.switch_page(p)


# ----------------------------------------------------------------------
# Enrutamiento principal (position="hidden" elimina el menú lateral en Login y App)
# ----------------------------------------------------------------------
auth_user = st.session_state.get("auth_user")

if not auth_user:
    login_nav = st.navigation(
        [st.Page(render_login, title="Ingreso al Sistema", url_path="login", default=True)],
        position="hidden",
    )
    login_nav.run()
else:
    pages = build_pages_for_role(str(auth_user["ROL"]))
    current_page = st.navigation(pages, position="hidden")
    render_top_chrome(auth_user, pages, current_page)
    current_page.run()
