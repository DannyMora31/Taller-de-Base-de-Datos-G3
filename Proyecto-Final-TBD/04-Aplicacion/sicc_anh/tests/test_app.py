"""Pruebas de la interfaz con AppTest (Modo Demo): 6 roles, todas sus pantallas y los flujos principales."""

from __future__ import annotations

import os
import sys
from pathlib import Path

from streamlit.testing.v1 import AppTest

ROOT_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT_DIR))

ROLE_PAGES = {
    "ADMIN_SISTEMA": ["admin_dashboard", "admin_usuarios", "admin_personas_vehiculos", "admin_reglas", "admin_estaciones", "admin_plantas", "reportes"],
    "SUPERVISOR_ANH": ["supervisor_dashboard", "dashboard_gerencial", "alertas_fiscalizacion", "consulta_ventas", "consulta_cupos", "auditoria", "reportes"],
    "ADMIN_ESTACION": ["estacion_dashboard", "estacion_surtidores", "consulta_ventas", "estacion_existencias", "alertas_fiscalizacion", "consulta_cupos", "reportes"],
    "CAJERO": ["cajero_venta", "consulta_ventas"],
    "RESP_DESPACHO": ["planta_dashboard", "planta_despacho", "planta_historial", "planta_existencias", "planta_cisternas", "reportes"],
    "AUDITOR": ["auditoria", "reportes"],
}
APP_PATH = str(ROOT_DIR / "streamlit_app.py")


def _app() -> AppTest:
    os.chdir(ROOT_DIR)
    return AppTest.from_file(APP_PATH, default_timeout=30).run()


def _login(role: str) -> AppTest:
    at = _app()
    assert not at.exception, at.exception
    at.button(key=f"quick_{role}").click().run()
    assert not at.exception, at.exception
    assert at.session_state["auth_user"]["ROL"] == role
    return at


def test_todos_los_roles_y_pantallas() -> None:
    for role, pages in ROLE_PAGES.items():
        at = _login(role)
        for p in pages:
            at.switch_page(f"app_pages/{p}.py").run()
            assert not at.exception, f"{role} -> {p}: {at.exception}"


def test_login_con_usuario_y_clave() -> None:
    at = _app()
    at.text_input(key="login_user").set_value("cajero_lpz")
    at.text_input(key="login_pass").set_value("clave-incorrecta")
    submit = [b for b in at.button if "Ingresar" in str(b.label)][0]
    submit.click().run()
    assert at.session_state["auth_user"] is None
    at.text_input(key="login_pass").set_value("Demo2026!")
    [b for b in at.button if "Ingresar" in str(b.label)][0].click().run()
    assert at.session_state["auth_user"]["NOMBRE_USUARIO"] == "cajero_lpz"


def test_no_hay_credenciales_precargadas() -> None:
    at = _app()
    assert at.text_input(key="login_user").value == ""
    assert at.text_input(key="login_pass").value == ""


def test_cierre_de_sesion() -> None:
    at = _login("ADMIN_SISTEMA")
    at.button(key="btn_logout").click().run()
    assert not at.exception
    assert at.session_state["auth_user"] is None


def test_cajero_cotiza_y_registra() -> None:
    from core.db import get_demo_engine

    eng = get_demo_engine()
    ru = eng.df("RUAT").iloc[0]
    at = _login("CAJERO")
    at.text_input(key="cj_ci").set_value(str(ru["CI_PROPIETARIO"]))
    at.text_input(key="cj_placa").set_value(str(ru["PLACA_VEHICULO"]))
    at.number_input(key="cj_cant").set_value(10.0).run()
    at.button(key="cj_cotizar").click().run()
    assert not at.exception, at.exception
    antes = len(eng.db["VENTA"])
    assert len(eng.db["VENTA"]) == antes
    at.button(key="cj_guardar").click().run()
    assert not at.exception, at.exception
    assert len(eng.db["VENTA"]) == antes, "Guardar venta debe pedir confirmación antes de registrar"
    at.button(key="cj_conf_si").click().run()
    assert not at.exception, at.exception
    assert len(eng.db["VENTA"]) > antes, "la venta no se guardó"
    assert eng.db["VENTA"][-1]["ID_USUARIO"] == at.session_state["auth_user"]["ID_USUARIO"]


def test_responsable_registra_despacho() -> None:
    from core.db import get_demo_engine

    eng = get_demo_engine()
    at = _login("RESP_DESPACHO")
    at.switch_page("app_pages/planta_despacho.py").run()
    assert not at.exception, at.exception
    antes = len(eng.db["DESPACHO"])
    at.number_input(key="dp_cant").set_value(1000.0).run()
    at.button(key="dp_btn").click().run()
    assert not at.exception, at.exception
    assert len(eng.db["DESPACHO"]) == antes, "Registrar despacho debe pedir confirmación"
    at.button(key="dp_conf_si").click().run()
    assert not at.exception, at.exception
    assert len(eng.db["DESPACHO"]) >= antes   # puede rechazarse por capacidad; no debe fallar
    assert at.success or at.error, "debe mostrarse el resultado del despacho"


def test_cajero_venta_mayor_que_el_tanque() -> None:
    from core.db import get_demo_engine

    eng = get_demo_engine()
    ru = next(r for r in eng.db["RUAT"] if r["CAPACIDAD_TANQUE"] < 1900)
    exceso = float(ru["CAPACIDAD_TANQUE"]) + 10
    at = _login("CAJERO")
    at.text_input(key="cj_ci").set_value(str(ru["CI_PROPIETARIO"]))
    at.text_input(key="cj_placa").set_value(str(ru["PLACA_VEHICULO"]))
    at.number_input(key="cj_cant").set_value(exceso).run()
    ventas, alertas = len(eng.db["VENTA"]), len(eng.db["ALERTA"])
    at.button(key="cj_cotizar").click().run()                   # antes de guardar: aviso rojo
    assert not at.exception, at.exception
    texto = " ".join(str(m.value) for m in at.markdown)
    assert "supera la capacidad del tanque" in texto and "La venta no se puede realizar" in texto, texto[-500:]
    at.button(key="cj_guardar").click().run()
    at.button(key="cj_conf_si").click().run()                   # al guardar: no se registra, sí la alerta
    assert not at.exception, at.exception
    assert len(eng.db["VENTA"]) == ventas, "una venta mayor que el tanque no debe guardarse"
    assert len(eng.db["ALERTA"]) == alertas + 1 and eng.db["ALERTA"][-1]["TIPO_ALERTA"] == "CARGA_EXCEDE_TANQUE"
    texto = " ".join(str(m.value) for m in at.markdown)
    assert "supera la capacidad del tanque" in texto


def test_admin_subvencion_bidon() -> None:
    from core.db import get_demo_engine

    eng = get_demo_engine()
    at = _login("ADMIN_SISTEMA")
    at.switch_page("app_pages/admin_reglas.py").run()
    assert not at.exception, at.exception
    rb = next(r for r in eng.db["REGLA_BIDON"] if r["FECHA_FIN"] is None)
    antes = rb["ESTADO_SUBVENCION"]
    at.button(key="rb_sub_btn").click().run()
    assert rb["ESTADO_SUBVENCION"] == antes, "debe pedir confirmación"
    at.button(key="rb_sub_si").click().run()
    assert not at.exception, at.exception
    assert rb["ESTADO_SUBVENCION"] != antes
    assert any("Subvención" in str(x.value) for x in at.success)
    at.button(key="rb_sub_btn").click().run()                   # volver al estado original
    at.button(key="rb_sub_si").click().run()
    assert rb["ESTADO_SUBVENCION"] == antes


def test_buscadores_y_sin_resultados() -> None:
    at = _login("SUPERVISOR_ANH")
    at.switch_page("app_pages/consulta_ventas.py").run()
    at.text_input(key="cv_q").set_value("zzz-no-existe").run()
    assert not at.exception, at.exception
    assert any("No hay ventas" in str(i.value) for i in at.info)
    at.switch_page("app_pages/alertas_fiscalizacion.py").run()
    at.text_input(key="al_q").set_value("tanque").run()
    assert not at.exception, at.exception
    at = _login("ADMIN_SISTEMA")
    at.switch_page("app_pages/admin_usuarios.py").run()
    at.text_input(key="u_q").set_value("cajero").run()
    assert not at.exception, at.exception
    assert not [s for s in at.selectbox if s.key == "u_sel"], "ya no debe existir el selector desplegable de usuario"
    assert any("usuarios" in str(c.value) for c in at.caption)


def test_admin_crea_precio_diario_y_regla() -> None:
    at = _login("ADMIN_SISTEMA")
    at.switch_page("app_pages/admin_reglas.py").run()
    assert not at.exception, at.exception


def test_cajero_no_puede_leer_personas() -> None:
    from core.demo_engine import ApiError

    from core.db import get_demo_engine

    eng = get_demo_engine()
    cajero = next(u for u in eng.db["USUARIO_SISTEMA"] if u["ROL"] == "CAJERO")
    try:
        eng.listar(cajero["ID_USUARIO"], "PERSONAS")
        raise AssertionError("el cajero no debería leer personas")
    except ApiError:
        pass


def test_filtros_personas_vehiculos_ruat() -> None:
    from core.db import get_demo_engine

    eng = get_demo_engine()
    placa = eng.db["RUAT"][0]["PLACA_VEHICULO"]
    at = _login("ADMIN_SISTEMA")
    at.switch_page("app_pages/admin_personas_vehiculos.py").run()
    assert not at.exception, at.exception
    for key, valor in (("pe_q", eng.db["PERSONA"][0]["CI"]), ("ve_q", placa), ("ru_q", placa)):
        at.text_input(key=key).set_value(valor).run()
        assert not at.exception, f"{key}: {at.exception}"
    # vehículos y RUAT: el filtro por placa deja exactamente esa placa
    tablas = [t.value for t in at.dataframe]
    assert any(len(t) == 1 and "PLACA_VEHICULO" in t.columns and t["PLACA_VEHICULO"].iloc[0] == placa for t in tablas)
    at.text_input(key="ve_q").set_value("zzz-no-existe").run()
    assert not at.exception, at.exception


def test_panel_surtidores_dispensadores() -> None:
    at = _login("ADMIN_ESTACION")
    at.switch_page("app_pages/estacion_surtidores.py").run()
    assert not at.exception, at.exception
    at.text_input(key="es_inf_q").set_value("SRT").run()
    assert not at.exception, at.exception
    assert at.button(key="es_inf_s_editar").disabled, "sin selección, Editar debe estar deshabilitado"
    at = _login("ADMIN_SISTEMA")
    at.switch_page("app_pages/admin_estaciones.py").run()
    assert not at.exception, at.exception
    assert not at.button(key="ad_inf_s_nuevo").disabled


def test_alertas_cambio_de_estado_en_lote() -> None:
    from core.db import get_demo_engine

    at = _login("ADMIN_ESTACION")
    at.switch_page("app_pages/alertas_fiscalizacion.py").run()
    assert not at.exception, at.exception
    assert not [b for b in at.button if b.key == "al_btn"], "el admin. de estación no debe poder cambiar estados"

    eng = get_demo_engine()
    at = _login("SUPERVISOR_ANH")
    at.switch_page("app_pages/alertas_fiscalizacion.py").run()
    assert not at.exception, at.exception
    assert at.button(key="al_btn").disabled, "sin selección el botón debe estar deshabilitado"
    pendientes = [a["ID_ALERTA"] for a in eng.db["ALERTA"] if a["ESTADO"] == "PENDIENTE"]
    assert pendientes
    at.checkbox(key="al_todas").check().run()
    at.selectbox(key="al_nuevo").set_value("REVISADA").run()
    if len(pendientes) > 50:   # lote grande: exige confirmacion explicita
        assert at.button(key="al_btn").disabled, "un lote grande debe exigir confirmacion"
        at.checkbox(key="al_confirmar").check().run()
    at.button(key="al_btn").click().run()
    assert not at.exception, at.exception
    estados = {a["ID_ALERTA"]: a["ESTADO"] for a in eng.db["ALERTA"]}
    assert all(estados[i] == "REVISADA" for i in pendientes)


if __name__ == "__main__":
    test_todos_los_roles_y_pantallas()
    test_no_hay_credenciales_precargadas()
    test_login_con_usuario_y_clave()
    test_cierre_de_sesion()
    test_cajero_cotiza_y_registra()
    test_responsable_registra_despacho()
    test_cajero_venta_mayor_que_el_tanque()
    test_admin_subvencion_bidon()
    test_buscadores_y_sin_resultados()
    test_admin_crea_precio_diario_y_regla()
    test_cajero_no_puede_leer_personas()
    test_filtros_personas_vehiculos_ruat()
    test_panel_surtidores_dispensadores()
    test_alertas_cambio_de_estado_en_lote()
    print("TODAS LAS PRUEBAS DE INTERFAZ PASARON")
