"""Panel de surtidores y dispensadores: búsqueda dinámica y CRUD (crear, listar/buscar, editar, cambiar estado, eliminar).

Lo usan ADMIN_ESTACION (solo su estación: el alcance lo aplica PKG_API) y ADMIN_SISTEMA (todas las estaciones).
La interfaz solo captura datos: validaciones, alcance, integridad (no borrar con ventas/despachos) y auditoría
se ejecutan en PKG_API.guardar (o en el motor del Modo Demo).
"""

from __future__ import annotations

from typing import Any

import pandas as pd
import streamlit as st

from core.config import ESTADOS_GENERALES, can_write
from core.db import DataService
from core.ui import aviso, buscador, conteo, filtrar_texto, numero_es, paginate_dataframe, tabla


# ----------------------------------------------------------------------
# Tipos de surtidor (familia de combustible). La base de datos los valida; aquí solo se presentan.
# ----------------------------------------------------------------------
TIPOS = {"GASOLINA": "Gasolina (normal, especial y premium)", "DIESEL": "Diésel", "GNV": "Gas natural (GNV)"}
TIPO_CORTO = {"GASOLINA": "Gasolina", "DIESEL": "Diésel", "GNV": "Gas (GNV)", "MIXTO": "Mixto (anterior)"}


def _unidad(tipo: str | None) -> str:
    return "m³" if tipo == "GNV" else "L"


def _combustibles_del_tipo(comb: pd.DataFrame, tipo: str | None) -> pd.DataFrame:
    """Combustibles que admite un surtidor: solo los de su familia (los MIXTO anteriores o sin tipo admiten todos)."""
    if tipo in TIPOS:
        return comb[comb["FAMILIA"] == tipo].reset_index(drop=True)
    return comb.reset_index(drop=True)


# ----------------------------------------------------------------------
# Utilidades
# ----------------------------------------------------------------------
def _flash(key: str, ok: bool, msg: str) -> None:
    st.session_state[f"{key}_flash"] = (ok, msg)
    if ok:  # los datos cambiaron: la fila seleccionada (por posición) ya no es confiable -> tablas nuevas
        for k in [k for k in st.session_state if str(k).startswith(f"{key}_tabla_")]:
            del st.session_state[k]
        st.session_state[f"{key}_ver"] = st.session_state.get(f"{key}_ver", 0) + 1


def _mostrar_flash(key: str) -> None:
    m = st.session_state.pop(f"{key}_flash", None)
    if m:
        ok, msg = m
        aviso(ok, msg)
        if not ok and "Inactivar" not in msg and ("historial" in msg or "asociad" in msg or "ORA-20140" in msg):
            st.info("Sugerencia: use **Inactivar** para dejarlo fuera de servicio sin perder el historial.", icon=":material/lightbulb:")


def _resultado(key: str, ok: bool, msg: str) -> None:
    """Tras guardar: si salió bien se cierra el diálogo y se recarga; si no, el error se muestra en el diálogo."""
    if ok:
        _flash(key, ok, msg)
        st.rerun()
    st.error(msg, icon=":material/error:")


def _etiqueta_surtidor(row: pd.Series, con_estacion: bool) -> str:
    base = str(row["CODIGO"])
    return f"{base} · {row['ESTACION']}" if con_estacion else base


def _fila_seleccionada(evento: Any, vista: pd.DataFrame) -> pd.Series | None:
    try:
        filas = evento.selection.rows
    except AttributeError:
        return None
    if not filas or filas[0] >= len(vista):
        return None
    return vista.iloc[filas[0]]


def _resultado_eliminar(key: str, ok: bool, msg: str) -> None:
    """Eliminar: si la base de datos lo rechaza por historial, el mensaje sugiere Inactivar (se muestra en la página)."""
    _flash(key, ok, msg)
    st.rerun()


# ----------------------------------------------------------------------
# Diálogos de surtidor
# ----------------------------------------------------------------------
@st.dialog("Nuevo surtidor")
def _dlg_nuevo_surtidor(svc: DataService, key: str, estaciones: pd.DataFrame, id_est_fijo: int | None) -> None:
    # Sin st.form: la unidad de la capacidad cambia según el tipo elegido.
    if id_est_fijo is None:
        activas = estaciones[estaciones["ESTADO"] == "ACTIVO"].reset_index(drop=True)
        if activas.empty:
            st.warning("No hay estaciones activas.")
            return
        i = st.selectbox("Estación", activas.index.tolist(), key=f"{key}_ns_est",
                         format_func=lambda k: f"{activas.loc[k, 'NOMBRE']} ({activas.loc[k, 'CIUDAD']})")
        id_est = int(activas.loc[i, "ID_ESTACION"])
    else:
        id_est = id_est_fijo
    tipo = st.selectbox("Tipo de combustible del surtidor", list(TIPOS), key=f"{key}_ns_tipo", format_func=lambda t: TIPOS[t],
                        help="Un surtidor atiende un solo tipo de combustible. Sus mangueras solo podrán ser de ese tipo.")
    unidad = _unidad(tipo)
    cap = st.number_input(f"Capacidad máxima del tanque ({unidad})", min_value=1000.0, max_value=200000.0,
                          value=10000.0 if tipo == "GNV" else 30000.0, step=1000.0, key=f"{key}_ns_cap_{tipo}",
                          help="Gas natural en metros cúbicos (m³); gasolina y diésel en litros (L).")
    st.caption({"GASOLINA": "Podrá tener mangueras de gasolina normal, especial y premium.",
                "DIESEL": "Podrá tener mangueras de diésel.",
                "GNV": "Podrá tener mangueras de gas natural (GNV)."}[tipo])
    if st.button("Crear surtidor", type="primary", width="stretch", key=f"{key}_ns_crear"):
        ok, msg = svc.guardar("SURTIDOR", "CREAR", {"ID_ESTACION": id_est, "FAMILIA": tipo, "CAPACIDAD_MAXIMA": float(cap)})
        _resultado(key, ok, msg)


@st.dialog("Editar surtidor")
def _dlg_editar_surtidor(svc: DataService, key: str, fila: dict) -> None:
    tipo = fila.get("TIPO")
    st.caption(f"Surtidor **{fila['CODIGO']}** · {fila['ESTACION']} · tipo **{TIPO_CORTO.get(tipo, 'sin tipo')}**")
    with st.form(f"{key}_f_es"):
        cap_actual = float(fila["CAPACIDAD_MAXIMA"]) if pd.notna(fila["CAPACIDAD_MAXIMA"]) else 30000.0
        cap = st.number_input(f"Capacidad máxima del tanque ({_unidad(tipo)})", min_value=1000.0, max_value=200000.0, value=cap_actual, step=1000.0,
                              help="Capacidad del tanque subterráneo del surtidor. No puede ser menor que la existencia actual.")
        st.caption("El tipo de combustible de un surtidor no se cambia: cree uno nuevo del tipo que necesite.")
        st.caption("La estación de un surtidor no se cambia: cree uno nuevo en la otra estación e inactive este.")
        if st.form_submit_button("Guardar cambios", type="primary", width="stretch"):
            ok, msg = svc.editar("SURTIDOR", int(fila["ID_SURTIDOR"]), {"CAPACIDAD_MAXIMA": float(cap)})
            _resultado(key, ok, msg)


# ----------------------------------------------------------------------
# Diálogos de dispensador
# ----------------------------------------------------------------------
@st.dialog("Nuevo dispensador")
def _dlg_nuevo_dispensador(svc: DataService, key: str, surt: pd.DataFrame, comb: pd.DataFrame, con_estacion: bool) -> None:
    activos = surt[surt["ESTADO"] == "ACTIVO"].reset_index(drop=True)
    if activos.empty:
        st.warning("Primero cree un surtidor activo.")
        return
    # Sin st.form: la lista de combustibles depende del tipo del surtidor elegido.
    i = st.selectbox("Surtidor", activos.index.tolist(), key=f"{key}_nd_surt",
                     format_func=lambda k: _etiqueta_surtidor(activos.loc[k], con_estacion) + f" · {TIPO_CORTO.get(activos.loc[k, 'TIPO'], 'sin tipo')}")
    tipo = activos.loc[i, "TIPO"] if pd.notna(activos.loc[i, "TIPO"]) else None
    opciones = _combustibles_del_tipo(comb, tipo)
    if opciones.empty:
        st.warning("No hay combustibles activos para este tipo de surtidor.")
        return
    if tipo in TIPOS:
        st.caption(f"Este surtidor es de tipo **{TIPO_CORTO[tipo]}**: solo se ofrecen combustibles de ese tipo.")
    j = st.selectbox("Combustible", opciones.index.tolist(), key=f"{key}_nd_comb_{activos.loc[i, 'ID_SURTIDOR']}",
                     format_func=lambda k: str(opciones.loc[k, "NOMBRE"]))
    manguera = st.text_input("Número de manguera", placeholder="Ej. M1", key=f"{key}_nd_mang")
    if st.button("Crear dispensador", type="primary", width="stretch", key=f"{key}_nd_crear"):
        ok, msg = svc.guardar("DISPENSADOR", "CREAR", {
            "ID_SURTIDOR": int(activos.loc[i, "ID_SURTIDOR"]), "ID_COMBUSTIBLE": int(opciones.loc[j, "ID_COMBUSTIBLE"]),
            "NUMERO_MANGUERA": manguera.strip(),
        })
        _resultado(key, ok, msg)


@st.dialog("Editar dispensador")
def _dlg_editar_dispensador(svc: DataService, key: str, fila: dict, comb: pd.DataFrame, surt: pd.DataFrame) -> None:
    st.caption(f"Dispensador **{fila['DISPENSADOR_LABEL']}** · surtidor {fila['SURTIDOR']}")
    t = surt.loc[surt["ID_SURTIDOR"] == fila["ID_SURTIDOR"], "TIPO"]
    tipo = t.iloc[0] if len(t) and pd.notna(t.iloc[0]) else None
    comb = _combustibles_del_tipo(comb, tipo)
    if tipo in TIPOS:
        st.caption(f"Surtidor de tipo **{TIPO_CORTO[tipo]}**: solo se ofrecen combustibles de ese tipo.")
    with st.form(f"{key}_f_ed"):
        c_act = int(fila["ID_COMBUSTIBLE"])
        # combustibles activos + el actual (aunque esté inactivo), para no cambiarlo sin querer
        c_lbl = {int(r["ID_COMBUSTIBLE"]): str(r["NOMBRE"]) for _, r in comb.iterrows() if r["ESTADO"] == "ACTIVO" or int(r["ID_COMBUSTIBLE"]) == c_act}
        c_ids = list(c_lbl)
        c_sel = st.selectbox("Combustible", c_ids, index=c_ids.index(c_act) if c_act in c_ids else 0, format_func=lambda i: c_lbl[i])
        manguera = st.text_input("Número de manguera", value=str(fila["NUMERO_MANGUERA"]), help="Identificador de la manguera en el surtidor, ej. M1.")
        st.caption("Si el dispensador ya registró ventas, la base de datos no permite cambiar su combustible.")
        if st.form_submit_button("Guardar cambios", type="primary", width="stretch"):
            datos = {"ID_COMBUSTIBLE": int(c_sel), "NUMERO_MANGUERA": manguera.strip()}
            ok, msg = svc.editar("DISPENSADOR", int(fila["ID_DISPENSADOR"]), datos)
            _resultado(key, ok, msg)


# ----------------------------------------------------------------------
# Confirmación de borrado (común)
# ----------------------------------------------------------------------
@st.dialog("Confirmar eliminación")
def _dlg_eliminar(svc: DataService, key: str, entidad: str, clave: int, etiqueta: str) -> None:
    st.warning(
        f"Se eliminará el {entidad.lower()} **{etiqueta}**. Esta acción no se puede deshacer.\n\n"
        "Si tiene ventas, despachos, mediciones o dispensadores asociados, la base de datos rechazará el borrado; "
        "en ese caso use **Inactivar**.",
        icon=":material/delete_forever:",
    )
    c1, c2 = st.columns(2)
    if c1.button("Cancelar", width="stretch", key=f"{key}_del_no"):
        st.rerun()
    if c2.button("Eliminar", type="primary", icon=":material/delete:", width="stretch", key=f"{key}_del_si"):
        ok, msg = svc.eliminar(entidad, clave)
        _resultado_eliminar(key, ok, msg)


# ----------------------------------------------------------------------
# Barra de acciones sobre la fila seleccionada
# ----------------------------------------------------------------------
def _acciones(key: str, sel: pd.Series | None, puede: bool, etiqueta_nuevo: str) -> dict[str, bool]:
    hay = sel is not None
    with st.container(horizontal=True, vertical_alignment="center"):
        nuevo = st.button(etiqueta_nuevo, icon=":material/add:", type="primary", disabled=not puede, key=f"{key}_nuevo")
        editar = st.button("Editar", icon=":material/edit:", disabled=not (puede and hay), key=f"{key}_editar")
        activo = hay and sel["ESTADO"] == "ACTIVO"
        estado = st.button(
            "Inactivar" if activo else "Activar",
            icon=":material/toggle_off:" if activo else ":material/toggle_on:",
            disabled=not (puede and hay), key=f"{key}_estado",
        )
        eliminar = st.button("Eliminar", icon=":material/delete:", disabled=not (puede and hay), key=f"{key}_eliminar")
        if not hay:
            st.caption("Marque la casilla de una fila de la tabla para editarla, inactivarla/activarla o eliminarla.")
    return {"nuevo": nuevo, "editar": editar, "estado": estado, "eliminar": eliminar}


# ----------------------------------------------------------------------
# Panel
# ----------------------------------------------------------------------
def render_infra_panel(svc: DataService, user: dict, key: str = "inf") -> None:
    rol = str(user["ROL"])
    nacional = rol == "ADMIN_SISTEMA"
    id_est_fijo = None if nacional else int(user["ID_ESTACION"])
    puede_s, puede_d = can_write(rol, "SURTIDOR"), can_write(rol, "DISPENSADOR")

    est = svc.listar("ESTACIONES")
    surt = svc.listar("SURTIDORES")
    disp = svc.listar("DISPENSADORES")
    comb = svc.listar("COMBUSTIBLES")
    if "TIPO" not in surt.columns:  # base de datos sin el script 27: sin tipo de surtidor
        surt["TIPO"], surt["UNIDAD"] = None, "L"
    comb_activos = comb[comb["ESTADO"] == "ACTIVO"].reset_index(drop=True)

    _mostrar_flash(key)

    # --- Resumen por surtidor (dispensadores y combustibles que atiende) ---
    if not disp.empty:
        resumen = disp.groupby("ID_SURTIDOR").agg(
            DISPENSADORES=("ID_DISPENSADOR", "count"),
            COMBUSTIBLES=("COMBUSTIBLE", lambda s: ", ".join(sorted(s.dropna().astype(str).unique()))),
        ).reset_index()
    else:
        resumen = pd.DataFrame(columns=["ID_SURTIDOR", "DISPENSADORES", "COMBUSTIBLES"])
    surt = surt.merge(resumen, on="ID_SURTIDOR", how="left")
    surt["DISPENSADORES"] = surt["DISPENSADORES"].fillna(0).astype(int)
    surt["COMBUSTIBLES"] = surt["COMBUSTIBLES"].fillna("")
    surt["TIPO_TXT"] = surt["TIPO"].map(lambda t: TIPO_CORTO.get(t, "—") if pd.notna(t) else "—")

    # --- Búsqueda dinámica y filtros (aplican a ambas pestañas) ---
    with st.container(border=True):
        cols = st.columns([2.4, 1.1, 1.4, 1.4, 1.5] if nacional else [2.4, 1.1, 1.4, 1.5])
        with cols[0]:
            q = buscador("Buscar", ("Estación, número" if nacional else "Número") + " de surtidor (ej. SRT-001), manguera o combustible", key=f"{key}_q")
        f_estado = cols[1].multiselect("Estado", ESTADOS_GENERALES, key=f"{key}_estado_f", placeholder="Todos")
        f_comb = cols[2].multiselect("Combustible", sorted(disp["COMBUSTIBLE"].dropna().unique().tolist()), key=f"{key}_comb_f", placeholder="Todos")
        f_tipo = cols[-1].multiselect("Tipo de surtidor", list(TIPO_CORTO.values()), key=f"{key}_tipo_f", placeholder="Todos")
        f_est = cols[3].multiselect("Estación", sorted(est["NOMBRE"].dropna().unique().tolist()), key=f"{key}_est_f", placeholder="Todas") if nacional else []

    vs = filtrar_texto(surt, q, ["CODIGO", "ESTACION", "DEPARTAMENTO", "COMBUSTIBLES"])
    vd = filtrar_texto(disp, q, ["DISPENSADOR_LABEL", "SURTIDOR", "NUMERO_MANGUERA", "COMBUSTIBLE", "ESTACION"])
    if f_estado:
        vs, vd = vs[vs["ESTADO"].isin(f_estado)], vd[vd["ESTADO"].isin(f_estado)]
    if f_est:
        vs, vd = vs[vs["ESTACION"].isin(f_est)], vd[vd["ESTACION"].isin(f_est)]
    if f_tipo:
        vs = vs[vs["TIPO_TXT"].isin(f_tipo)]
        vd = vd[vd["ID_SURTIDOR"].isin(vs["ID_SURTIDOR"])]
    if f_comb:
        vd = vd[vd["COMBUSTIBLE"].isin(f_comb)]
        vs = vs[vs["ID_SURTIDOR"].isin(disp.loc[disp["COMBUSTIBLE"].isin(f_comb), "ID_SURTIDOR"])]

    m = st.columns(4)
    m[0].metric("Surtidores (filtro)", f"{numero_es(len(vs), 0)}", border=True)
    m[1].metric("Surtidores activos", f"{numero_es(int((surt['ESTADO'] == 'ACTIVO').sum()), 0)} / {numero_es(len(surt), 0)}", border=True)
    m[2].metric("Dispensadores (filtro)", f"{numero_es(len(vd), 0)}", border=True)
    m[3].metric("Dispensadores activos", f"{numero_es(int((disp['ESTADO'] == 'ACTIVO').sum()), 0)} / {numero_es(len(disp), 0)}", border=True)

    t1, t2 = st.tabs([f"Surtidores ({len(vs)})", f"Dispensadores ({len(vd)})"])

    # --- Surtidores ---
    with t1:
        cols_s = ["CODIGO"] + (["ESTACION", "DEPARTAMENTO"] if nacional else []) + ["TIPO_TXT", "CAPACIDAD_MAXIMA", "UNIDAD", "DISPENSADORES", "COMBUSTIBLES", "ESTADO"]
        conteo(len(vs), len(surt), "surtidores")
        pag_s = paginate_dataframe(vs.reset_index(drop=True), f"{key}_s", 10)
        ev_s = tabla(pag_s[cols_s] if not pag_s.empty else pag_s, alt="Surtidores", seleccion="single-row",
                     key=f"{key}_tabla_s{st.session_state.get(f'{key}_ver', 0)}", column_config={"TIPO_TXT": "Tipo", "CAPACIDAD_MAXIMA": "Capacidad", "UNIDAD": "Unidad"},
                     vacio="No hay surtidores que coincidan con la búsqueda.")
        sel_s = _fila_seleccionada(ev_s, pag_s)
        acc = _acciones(f"{key}_s", sel_s, puede_s, "Nuevo surtidor")
        if acc["nuevo"]:
            _dlg_nuevo_surtidor(svc, key, est, id_est_fijo)
        elif sel_s is not None and acc["editar"]:
            _dlg_editar_surtidor(svc, key, sel_s.to_dict())
        elif sel_s is not None and acc["estado"]:
            nuevo = "INACTIVO" if sel_s["ESTADO"] == "ACTIVO" else "ACTIVO"
            ok, msg = svc.cambiar_estado("SURTIDOR", int(sel_s["ID_SURTIDOR"]), nuevo)
            _flash(key, ok, msg)
            st.rerun()
        elif sel_s is not None and acc["eliminar"]:
            _dlg_eliminar(svc, key, "SURTIDOR", int(sel_s["ID_SURTIDOR"]), str(sel_s["CODIGO"]))

    # --- Dispensadores ---
    with t2:
        cols_d = ["DISPENSADOR_LABEL", "SURTIDOR"] + (["ESTACION"] if nacional else []) + ["NUMERO_MANGUERA", "COMBUSTIBLE", "UNIDAD", "ESTADO"]
        conteo(len(vd), len(disp), "dispensadores")
        pag_d = paginate_dataframe(vd.reset_index(drop=True), f"{key}_d", 10)
        ev_d = tabla(pag_d[cols_d] if not pag_d.empty else pag_d, alt="Dispensadores", seleccion="single-row",
                     key=f"{key}_tabla_d{st.session_state.get(f'{key}_ver', 0)}",
                     vacio="No hay dispensadores que coincidan con la búsqueda.")
        sel_d = _fila_seleccionada(ev_d, pag_d)
        acc = _acciones(f"{key}_d", sel_d, puede_d, "Nuevo dispensador")
        if acc["nuevo"]:
            _dlg_nuevo_dispensador(svc, key, surt, comb_activos, nacional)
        elif sel_d is not None and acc["editar"]:
            _dlg_editar_dispensador(svc, key, sel_d.to_dict(), comb, surt)
        elif sel_d is not None and acc["estado"]:
            nuevo = "INACTIVO" if sel_d["ESTADO"] == "ACTIVO" else "ACTIVO"
            ok, msg = svc.cambiar_estado("DISPENSADOR", int(sel_d["ID_DISPENSADOR"]), nuevo)
            _flash(key, ok, msg)
            st.rerun()
        elif sel_d is not None and acc["eliminar"]:
            _dlg_eliminar(svc, key, "DISPENSADOR", int(sel_d["ID_DISPENSADOR"]), str(sel_d["DISPENSADOR_LABEL"]))
