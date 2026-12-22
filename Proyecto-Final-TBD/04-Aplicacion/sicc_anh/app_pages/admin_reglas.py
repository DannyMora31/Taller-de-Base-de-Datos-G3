"""Reglas de cupo, precio subvencionado, bidón y precio internacional diario - ADMIN_SISTEMA.

Las reglas no se editan: se cierra la vigencia y se crea una nueva (queda historial). La base de datos
cierra automáticamente la regla abierta de la misma clave al crear la nueva.
"""

from __future__ import annotations

from datetime import date

import streamlit as st

from core.config import GRUPOS_COMBUSTIBLE
from core.db import DataService
from core.ui import aviso, fecha_es, flash, mostrar_flash, render_page_header, require_role, resultado, tabla

require_role(["ADMIN_SISTEMA"])
svc = DataService()

render_page_header("Reglas y precios", "Cupos por tipo de vehículo, precio subvencionado, regla de bidón y precio internacional diario.", icon=":material/gavel:")
mostrar_flash("fx_admin_reglas")

tv = svc.listar("TIPOS_VEHICULO")
ts = svc.listar("TIPOS_SERVICIO")
cb = svc.listar("COMBUSTIBLES")

t1, t2, t3, t4 = st.tabs(["Cupos", "Precio subvencionado", "Bidón", "Precio internacional diario"])


def cerrar(entidad: str, df, pk: str, key: str) -> None:
    abiertas = df[df["ESTADO"] == "ACTIVO"]
    if abiertas.empty:
        return
    with st.expander("Cerrar vigencia de una regla", icon=":material/event_busy:"):
        a, b, c = st.columns([2, 1.3, 1])
        sel = a.selectbox("Regla activa", abiertas[pk].tolist(), key=f"{key}_c_sel")
        fin = b.date_input("Fecha de cierre", value=date.today(), key=f"{key}_c_fin", format="DD/MM/YYYY")
        c.write("")
        if c.button("Cerrar", key=f"{key}_c_btn", icon=":material/check:"):
            ok, msg = svc.guardar(entidad, "CERRAR_VIGENCIA", {"FECHA_FIN": fin}, int(sel))
            resultado("fx_admin_reglas", ok, msg)


@st.dialog("Confirmar cambio de subvención")
def _dlg_subvencion(id_rb: int, actual: str, nuevo: str) -> None:
    efecto = ("las ventas en bidón volverán a tener la cantidad subvencionada de la regla" if nuevo == "ACTIVA"
              else "todas las ventas en bidón se cobrarán a precio internacional")
    st.warning(f"La subvención del bidón (regla {id_rb}) pasará de **{actual}** a **{nuevo}**: {efecto}.", icon=":material/warning:")
    a, b = st.columns(2)
    if a.button("Cancelar", width="stretch", key="rb_sub_no"):
        st.rerun()
    if b.button("Confirmar", type="primary", icon=":material/check:", width="stretch", key="rb_sub_si"):
        ok, msg = svc.cambiar_subvencion_bidon(id_rb, nuevo)
        if ok:
            flash("fx_admin_reglas", ok, msg)
            st.rerun()
        aviso(ok, msg)


with t1:
    rc = svc.listar("REGLAS_CUPO")
    tabla(rc[["ID_REGLA_CUPO", "TIPO_VEHICULO", "TIPO_SERVICIO", "GRUPO", "PERIODO_DIAS", "CANTIDAD_MAXIMA", "FECHA_INICIO", "FECHA_FIN", "ESTADO"]],
          alt="Reglas de cupo")
    st.caption("**Cupo**: cantidad máxima a precio subvencionado por persona y periodo, según el tipo de vehículo y de servicio.")
    with st.expander("Nueva regla de cupo", icon=":material/add:"):
        with st.form("f_cupo"):
            a, b = st.columns(2)
            i = a.selectbox("Tipo de vehículo", tv["ID_TIPO_VEHICULO"].tolist(), format_func=lambda x: str(tv.set_index("ID_TIPO_VEHICULO").loc[x, "NOMBRE"]))
            j = b.selectbox("Tipo de servicio", ts["ID_TIPO_SERVICIO"].tolist(), format_func=lambda x: str(ts.set_index("ID_TIPO_SERVICIO").loc[x, "NOMBRE"]))
            g = a.selectbox("Grupo", GRUPOS_COMBUSTIBLE)
            p = b.number_input("Periodo (días)", min_value=1, value=7)
            q = a.number_input("Cantidad máxima por periodo", min_value=0.1, value=40.0)
            ini = b.date_input("Vigente desde", value=date.today(), format="DD/MM/YYYY")
            if st.form_submit_button("Crear regla", type="primary"):
                ok, msg = svc.guardar("REGLA_CUPO", "CREAR", {"ID_TIPO_VEHICULO": int(i), "ID_TIPO_SERVICIO": int(j), "GRUPO": g, "PERIODO_DIAS": int(p), "CANTIDAD_MAXIMA": float(q), "FECHA_INICIO": ini})
                resultado("fx_admin_reglas", ok, msg)
    cerrar("REGLA_CUPO", rc, "ID_REGLA_CUPO", "rc")

with t2:
    rp = svc.listar("REGLAS_PRECIO")
    tabla(rp[["ID_REGLA_PRECIO", "COMBUSTIBLE", "PRECIO_SUBVENCIONADO", "FECHA_INICIO", "FECHA_FIN", "ESTADO"]], alt="Reglas de precio")
    st.caption("Solo la gasolina normal y el diésel tienen precio subvencionado; los demás combustibles se venden a precio internacional.")
    with st.expander("Nuevo precio subvencionado", icon=":material/add:"):
        cbs = cb[cb["FAMILIA"].isin(["GASOLINA", "DIESEL"])]
        with st.form("f_precio"):
            i = st.selectbox("Combustible", cbs["ID_COMBUSTIBLE"].tolist(), format_func=lambda x: str(cbs.set_index("ID_COMBUSTIBLE").loc[x, "NOMBRE"]))
            pr = st.number_input("Precio subvencionado (Bs por unidad)", min_value=0.0, value=3.74, step=0.01, format="%.3f")
            ini = st.date_input("Vigente desde", value=date.today(), key="rp_ini", format="DD/MM/YYYY")
            if st.form_submit_button("Crear regla", type="primary"):
                ok, msg = svc.guardar("REGLA_PRECIO", "CREAR", {"ID_COMBUSTIBLE": int(i), "PRECIO_SUBVENCIONADO": float(pr), "FECHA_INICIO": ini})
                resultado("fx_admin_reglas", ok, msg)
    cerrar("REGLA_PRECIO", rp, "ID_REGLA_PRECIO", "rp")

with t3:
    rb = svc.listar("REGLAS_BIDON")
    tabla(rb[["ID_REGLA_BIDON", "PERIODO_DIAS", "CANTIDAD_TOPE", "CANTIDAD_SUBVENCIONADA", "ESTADO_SUBVENCION", "FECHA_INICIO", "FECHA_FIN", "ESTADO"]],
          alt="Reglas de bidón", vacio="No hay reglas de bidón: la venta en bidón está prohibida.")
    st.caption("**Bidón**: venta en recipiente, sin vehículo. Con la subvención INACTIVA todo lo vendido en bidón se cobra a precio internacional.")
    vigentes = rb[rb["ESTADO"] == "ACTIVO"]
    with st.container(border=True):
        st.subheader("Subvención del bidón", icon=":material/price_change:")
        if vigentes.empty:
            st.caption("No hay una regla de bidón vigente.")
        else:
            info_rb = vigentes.set_index("ID_REGLA_BIDON")
            id_rb = st.selectbox("Regla vigente", info_rb.index.tolist(), key="rb_sub_sel",
                                 format_func=lambda i: f"Regla {i} · desde {fecha_es(info_rb.loc[i, 'FECHA_INICIO'], False)} · subvención {info_rb.loc[i, 'ESTADO_SUBVENCION']}") \
                if len(info_rb) > 1 else info_rb.index[0]
            actual = str(info_rb.loc[id_rb, "ESTADO_SUBVENCION"])
            nuevo_sub = "INACTIVA" if actual == "ACTIVA" else "ACTIVA"
            st.markdown(f"Regla **{id_rb}**: subvención actualmente **{actual}**.")
            if st.button("Desactivar subvención" if actual == "ACTIVA" else "Activar subvención", key="rb_sub_btn",
                         type="primary", icon=":material/toggle_off:" if actual == "ACTIVA" else ":material/toggle_on:"):
                _dlg_subvencion(int(id_rb), actual, nuevo_sub)
    with st.expander("Nueva regla de bidón", icon=":material/add:"):
        with st.form("f_bidon"):
            a, b = st.columns(2)
            p = a.number_input("Periodo (días)", min_value=1, value=7, key="rb_p")
            top = b.number_input("Tope total por periodo", min_value=1.0, value=60.0)
            sub = a.number_input("Cantidad subvencionada", min_value=0.1, value=20.0)
            est = b.selectbox("Subvención", ["ACTIVA", "INACTIVA"], help="INACTIVA: lo vendido en bidón se cobra a precio internacional.")
            ini = a.date_input("Vigente desde", value=date.today(), key="rb_ini", format="DD/MM/YYYY")
            if st.form_submit_button("Crear regla", type="primary"):
                ok, msg = svc.guardar("REGLA_BIDON", "CREAR", {"PERIODO_DIAS": int(p), "CANTIDAD_TOPE": float(top), "CANTIDAD_SUBVENCIONADA": float(sub), "ESTADO_SUBVENCION": est, "FECHA_INICIO": ini})
                resultado("fx_admin_reglas", ok, msg)
    cerrar("REGLA_BIDON", rb, "ID_REGLA_BIDON", "rb")

with t4:
    pd_ = svc.listar("PRECIOS_DIARIOS")
    tabla(pd_.head(60)[["FECHA", "COMBUSTIBLE", "TIPO_CAMBIO_DOLAR", "PRECIO_INTERNACIONAL_USD", "PRECIO_INTERNACIONAL_BS"]], alt="Precios internacionales diarios")
    st.caption("El precio en Bs lo calcula la base de datos (USD × tipo de cambio). Se aplica el último precio con fecha menor o igual al día de la venta.")
    with st.expander("Registrar precio del día", icon=":material/add:"):
        with st.form("f_pd"):
            a, b = st.columns(2)
            i = a.selectbox("Combustible", cb["ID_COMBUSTIBLE"].tolist(), format_func=lambda x: str(cb.set_index("ID_COMBUSTIBLE").loc[x, "NOMBRE"]), key="pd_c")
            f = b.date_input("Fecha", value=date.today(), key="pd_f", format="DD/MM/YYYY")
            usd = a.number_input("Precio internacional (USD)", min_value=0.0, value=1.30, step=0.01, format="%.4f")
            tc = b.number_input("Tipo de cambio (Bs por USD)", min_value=0.01, value=6.96, step=0.01)
            if st.form_submit_button("Registrar", type="primary"):
                ok, msg = svc.guardar("PRECIO_DIARIO", "CREAR", {"ID_COMBUSTIBLE": int(i), "FECHA": f, "PRECIO_INTERNACIONAL_USD": float(usd), "TIPO_CAMBIO_DOLAR": float(tc)})
                resultado("fx_admin_reglas", ok, msg)
