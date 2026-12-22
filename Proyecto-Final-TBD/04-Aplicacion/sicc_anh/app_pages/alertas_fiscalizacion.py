"""Alertas de fiscalización. SUPERVISOR_ANH (todas, puede cambiar el estado) y ADMIN_ESTACION (solo su estación, lectura)."""

from __future__ import annotations

import streamlit as st

from core.charts import echarts_horizontal_bar
from core.config import ESTADOS_ALERTA, TIPOS_ALERTA, can_write
from core.db import DataService
from core.ui import aviso, buscador, conteo, csv_download_button, filtrar_texto, numero_es, paginate_dataframe, render_page_header, require_role, tabla

user = require_role(["SUPERVISOR_ANH", "ADMIN_ESTACION"])
svc = DataService()
rol = user["ROL"]
# Solo el supervisor cambia estados; PKG_API.guardar vuelve a validar el rol en la base de datos.
puede_editar = rol == "SUPERVISOR_ANH" and can_write(rol, "ALERTA")

render_page_header(
    "Alertas de fiscalización" if rol == "SUPERVISOR_ANH" else "Alertas de mi estación",
    "Alertas generadas automáticamente por PKG_OPERACIONES. Cada alerta se ancla a una venta, una placa o un CI.",
    icon=":material/warning:",
)

df = svc.listar("ALERTAS")

with st.container(border=True):
    q = buscador("Buscar alerta", "Placa, CI, tipo de alerta o descripción (ej. tanque)", key="al_q")
    f1, f2, f3 = st.columns(3)
    tipos = f1.multiselect("Tipo de alerta", TIPOS_ALERTA, key="al_tipo", placeholder="Todos")
    estados = f2.multiselect("Estado", ESTADOS_ALERTA, default=["PENDIENTE"], key="al_estado", placeholder="Todos")
    if rol == "SUPERVISOR_ANH":
        ests = f3.multiselect("Estación", sorted(df["ESTACION"].dropna().unique().tolist()), key="al_est", placeholder="Todas")
    else:
        ests = []

v = filtrar_texto(df, q, ["PLACA", "CI", "TIPO_ALERTA", "DESCRIPCION"])
if tipos:
    v = v[v["TIPO_ALERTA"].isin(tipos)]
if estados:
    v = v[v["ESTADO"].isin(estados)]
if ests:
    v = v[v["ESTACION"].isin(ests)]

m1, m2, m3 = st.columns(3)
m1.metric("Alertas en el filtro", f"{numero_es(len(v), 0)}", border=True)
m2.metric("Pendientes", f"{numero_es(int((df['ESTADO'] == 'PENDIENTE').sum()), 0)}", border=True)
m3.metric("Tipos distintos", f"{numero_es(v['TIPO_ALERTA'].nunique(), 0)}", border=True)

c_tab, c_g = st.columns([1.8, 1.0])
with c_g:
    with st.container(border=True):
        st.subheader("Por tipo", icon=":material/bar_chart:")
        por_tipo = v.groupby("TIPO_ALERTA", as_index=False).size().rename(columns={"size": "TOTAL"})
        echarts_horizontal_bar(por_tipo, "TIPO_ALERTA", "TOTAL", "Alertas", "Alertas por tipo", color="#FF9900", height=300)
with c_tab:
    with st.container(border=True):
        st.subheader("Detalle", icon=":material/list:")
        cols = ["ID_ALERTA", "FECHA_HORA", "TIPO_ALERTA", "ESTACION", "PLACA", "CI", "ESTADO", "DESCRIPCION"]
        if rol == "ADMIN_ESTACION":
            cols.remove("ESTACION")
        conteo(len(v), len(df), "alertas")
        pag = paginate_dataframe(v[cols].reset_index(drop=True), "al", 10)
        if puede_editar and not pag.empty:
            st.caption("Marque una o varias filas (casilla a la izquierda) para cambiarles el estado.")
        evento = tabla(
            pag, alt="Detalle de alertas", column_config={"TIPO_ALERTA": "Tipo"},
            vacio="No hay alertas que coincidan con la búsqueda y los filtros.",
            **({"seleccion": "multi-row", "key": f"al_tabla_v{st.session_state.get('al_ver', 0)}_p{st.session_state.get('al_page', 1)}"} if puede_editar else {}),
        )
        csv_download_button(v[cols], "Exportar CSV", "alertas.csv", "al_csv")

if puede_editar:
    m = st.session_state.pop("al_flash", None)
    if m:
        aviso(*m)

    filas = list(getattr(getattr(evento, "selection", None), "rows", []) or [])
    seleccion = [int(pag.iloc[i]["ID_ALERTA"]) for i in filas if i < len(pag)]
    with st.container(border=True):
        st.subheader("Cambiar estado de las alertas seleccionadas", icon=":material/edit_note:")
        # "Todas" solo con algun filtro activo: evita cambiar toda la tabla por un clic accidental.
        filtro_activo = bool(q) or bool(tipos) or bool(ests) or (0 < len(estados) < len(ESTADOS_ALERTA))
        todas = st.checkbox(
            f"Aplicar a todas las alertas del filtro actual ({numero_es(len(v), 0)}) en lugar de la selección",
            key="al_todas", disabled=not filtro_activo,
            help=None if filtro_activo else "Active al menos un filtro (tipo, estado, estación o búsqueda) para usar esta opción.",
        )
        if not filtro_activo:
            st.caption("Para cambiar todas a la vez, primero filtre por tipo, estado, estación o búsqueda.")
            todas = False
        ids = [int(x) for x in v["ID_ALERTA"].tolist()] if todas else seleccion
        UMBRAL_CONFIRMAR = 50
        confirmado = True
        if len(ids) > UMBRAL_CONFIRMAR:
            confirmado = st.checkbox(
                f"Confirmo que quiero cambiar {numero_es(len(ids), 0)} alertas. Esta acción queda registrada en la auditoría.",
                key="al_confirmar",
            )
        a, b, c = st.columns([2, 1.2, 1], vertical_alignment="bottom")
        if ids:
            resumen = ", ".join(f"#{i}" for i in ids[:12]) + (f" y {len(ids) - 12} más" if len(ids) > 12 else "")
            a.markdown(f"**{numero_es(len(ids), 0)} alerta(s):** {resumen}")
        else:
            a.caption("No hay alertas seleccionadas. Marque filas en la tabla de detalle.")
        nuevo = b.selectbox("Nuevo estado", ESTADOS_ALERTA, key="al_nuevo")
        if c.button("Actualizar", type="primary", icon=":material/check:", key="al_btn", disabled=not ids or not confirmado, width="stretch"):
            # Una sola llamada (CAMBIAR_ESTADO_LOTE): todo o nada, validado y auditado en la base de datos.
            with st.spinner("Actualizando alertas…"):
                ok, msg = svc.cambiar_estado_lote("ALERTA", ids, nuevo)
            if ok:
                msg = f"{numero_es(len(ids), 0)} alerta(s) pasaron a {nuevo}.".replace(",", ".")
            else:
                msg = f"No se completó el cambio: {msg}"
            st.session_state["al_flash"] = (ok, msg)
            # limpiar la selección: una clave nueva crea una tabla nueva (borrar el estado no basta: el navegador la conserva)
            for k in [k for k in st.session_state if str(k).startswith("al_tabla_") or k in ("al_todas", "al_confirmar")]:
                del st.session_state[k]
            st.session_state["al_ver"] = st.session_state.get("al_ver", 0) + 1
            st.rerun()
