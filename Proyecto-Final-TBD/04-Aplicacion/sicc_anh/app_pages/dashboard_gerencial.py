"""Dashboard gerencial (enunciado 3.8) - SUPERVISOR_ANH.

Nueve indicadores analíticos calculados en Oracle (vistas V_DASH_* entregadas por PKG_DASH), en tres bloques,
uno por integrante del equipo. La pantalla solo filtra, ordena y grafica: los cálculos viven en la base de datos.
Requiere el modo Oracle (no hay datos simulados).
"""

from __future__ import annotations

from datetime import date, timedelta

import pandas as pd
import streamlit as st

from core.charts import echarts_donut, echarts_horizontal_bar, echarts_simple_bar
from core.db import DataService
from core.ui import numero_es, render_page_header, require_role, tabla

user = require_role(["SUPERVISOR_ANH"])
svc = DataService()

render_page_header(
    "Dashboard gerencial",
    "Indicadores analíticos para decidir: a quién fiscalizar, qué estaciones auditar o reabastecer y cuándo reforzar el control.",
    icon=":material/monitoring:",
    show_conn=True,
)

if not svc.is_oracle:
    st.info(
        "El dashboard gerencial calcula sus indicadores en Oracle con datos reales. "
        "Active el modo Oracle (botón «Probar conexión Oracle») para verlo.",
        icon=":material/database:",
    )
    st.stop()

DIAS = ["Lun", "Mar", "Mié", "Jue", "Vie", "Sáb", "Dom"]


def num(df: pd.DataFrame, *cols: str) -> pd.DataFrame:
    for c in cols:
        if c in df.columns:
            df[c] = pd.to_numeric(df[c], errors="coerce")
    return df


def n0(x) -> str:
    return numero_es(x, 0)


def explicacion(que: str, decision: str) -> None:
    st.caption(f"**Qué mide:** {que}")
    st.caption(f"**Decisión que permite:** {decision}")


# ----------------------------------------------------------------------
# Filtros globales: periodo, estación y categoría de vehículo
# ----------------------------------------------------------------------
periodo_ref = svc.dash("VENTAS_PERIODO")
if periodo_ref.empty:
    st.warning("Todavía no hay ventas registradas para calcular los indicadores.", icon=":material/info:")
    st.stop()
corte = pd.to_datetime(periodo_ref["FECHA_CORTE"].iloc[0]).date()
estaciones = svc.dash("BALANCE")[["ID_ESTACION", "ESTACION"]].drop_duplicates().sort_values("ESTACION")
est_opciones = {int(r.ID_ESTACION): str(r.ESTACION) for r in estaciones.itertuples()}
try:
    tv = svc.listar("TIPOS_VEHICULO")
    cat_opciones = {int(r.ID_TIPO_VEHICULO): str(r.NOMBRE) for r in tv.itertuples()}
except Exception:  # catálogo no disponible: se filtra sin categoría
    cat_opciones = {}

with st.container(border=True):
    f1, f2, f3 = st.columns([1.4, 1.2, 1.2])
    rango = f1.date_input("Periodo", value=(corte - timedelta(days=29), corte), max_value=date.today(), format="DD/MM/YYYY", key="gd_periodo",
                          help="Los indicadores de ventas y alertas se calculan dentro de este periodo.")
    id_est = f2.selectbox("Estación", [None, *est_opciones], format_func=lambda k: "Todas" if k is None else est_opciones[k], key="gd_est")
    id_cat = f3.selectbox("Categoría de vehículo", [None, *cat_opciones], format_func=lambda k: "Todas" if k is None else cat_opciones[k], key="gd_cat",
                          disabled=not cat_opciones)
    st.caption(f"Los datos de ventas llegan hasta el **{corte.strftime('%d/%m/%Y')}**. «Últimos 14 o 30 días» se cuentan hasta esa fecha.")

if isinstance(rango, (tuple, list)) and len(rango) == 2:
    desde, hasta = rango
else:
    st.info("Elija la fecha inicial y la final del periodo.", icon=":material/date_range:")
    st.stop()

base = {"desde": desde, "hasta": hasta, "id_estacion": id_est, "id_tipo_vehiculo": id_cat}

# ----------------------------------------------------------------------
# Situaciones críticas (resumen)
# ----------------------------------------------------------------------
aut_all = num(svc.dash("AUTONOMIA", id_estacion=id_est), "DIAS_AUTONOMIA")
per_all = svc.dash("VENTAS_PERIODO", id_estacion=id_est)
ale_all = svc.dash("ALERTAS", **base)
cru_all = svc.dash("CRUZADO", **base)
acu_all = svc.dash("ACUM_24H", **base)

st.subheader("Situaciones críticas", icon=":material/crisis_alert:")
k = st.columns(5)
k[0].metric("Autonomía crítica", n0(aut_all.loc[aut_all["NIVEL"] == "CRITICO", "ID_ESTACION"].nunique()), border=True,
            help="Estaciones con algún combustible para menos de 3 días de venta.")
k[1].metric("Ventas inusuales", n0((per_all["NIVEL"] == "INUSUAL").sum()), border=True,
            help="Estaciones cuyas ventas de los últimos 14 días superan en más de 30% a los 14 días previos.")
k[2].metric("Alertas pendientes", n0((ale_all["ESTADO"] == "PENDIENTE").sum()) if not ale_all.empty else "0", border=True,
            help="Alertas sin revisar en el periodo.")
k[3].metric("Abastecimiento cruzado", n0(cru_all["PLACA_VEHICULO"].nunique()) if not cru_all.empty else "0", border=True,
            help="Vehículos que cargaron en estaciones lejanas en un tiempo imposible de recorrer.")
k[4].metric("Más de 2× su tanque", n0(acu_all["PLACA_VEHICULO"].nunique()) if not acu_all.empty else "0", border=True,
            help="Vehículos que compraron en 24 horas más del doble de la capacidad de su tanque.")

tab1, tab2, tab3 = st.tabs([
    ":material/person_search: Fiscalización del consumo",
    ":material/local_gas_station: Estaciones y control volumétrico",
    ":material/notifications_active: Alertas y comportamiento",
])

# ======================================================================
# BLOQUE 1 - Fiscalización del consumo
# ======================================================================
with tab1:
    # --- Indicador 1 ---
    with st.container(border=True):
        st.subheader("1. Consumo real frente al cupo esperado", icon=":material/speed:")
        explicacion("personas cuyo consumo en un bloque de cupo supera el cupo esperado de su vehículo (el umbral se ajusta abajo).",
                    "a quién fiscalizar primero: se atiende de mayor a menor exceso.")
        umbral = st.slider("Mostrar consumos de al menos este % del cupo", 100, 500, 150, 10, key="gd_pct")
        d1 = num(svc.dash("CONSUMO_EXCESO", desde=desde, hasta=hasta, min_pct=umbral), "PCT_DEL_CUPO", "CUPO_ESPERADO", "CONSUMO_REAL_TOTAL", "DIFERENCIA")
        if d1.empty:
            st.info("Ningún consumo supera ese umbral en el periodo.", icon=":material/info:")
        else:
            a = st.columns(3)
            a[0].metric("Casos (persona y bloque)", n0(len(d1)), border=True)
            a[1].metric("Personas distintas", n0(d1["CI"].nunique()), border=True)
            a[2].metric("Mayor consumo", f"{numero_es(d1['PCT_DEL_CUPO'].max(), 0)}% del cupo", border=True)
            top = d1.groupby(["CI", "PERSONA"], as_index=False)["PCT_DEL_CUPO"].max().sort_values("PCT_DEL_CUPO", ascending=False).head(10)
            top["PERSONA_CI"] = top["PERSONA"] + " · " + top["CI"].astype(str)
            echarts_horizontal_bar(top, "PERSONA_CI", "PCT_DEL_CUPO", "% del cupo", "Personas con mayor exceso sobre su cupo", color="#C62828", height=330)
            tabla(d1.head(200)[["CI", "PERSONA", "GRUPO", "BLOQUE_DESDE", "BLOQUE_HASTA", "CUPO_ESPERADO", "CONSUMO_REAL_TOTAL", "DIFERENCIA", "PCT_DEL_CUPO"]],
                  alt="Detalle de consumo frente al cupo", column_config={"PCT_DEL_CUPO": "% del cupo", "CUPO_ESPERADO": "Cupo esperado",
                  "CONSUMO_REAL_TOTAL": "Consumo real", "DIFERENCIA": "Exceso", "BLOQUE_DESDE": "Bloque desde", "BLOQUE_HASTA": "Bloque hasta"})
            st.caption("Se muestran los 200 casos de mayor exceso.")

    # --- Indicador 2 ---
    with st.container(border=True):
        st.subheader("2. Vehículos con más del doble de su tanque en 24 horas", icon=":material/oil_barrel:")
        explicacion("compras que, sumadas en una ventana de 24 horas, superan 2 veces la capacidad del tanque del vehículo en RUAT.",
                    "investigar o bloquear el vehículo: sugiere acumulación para reventa o uso de bidones.")
        d2 = num(acu_all.copy(), "VECES_TANQUE", "ACUM_24H", "CAPACIDAD_TANQUE")
        if d2.empty:
            st.info("Ningún vehículo supera 2 veces su tanque en 24 horas con estos filtros.", icon=":material/info:")
        else:
            a = st.columns(3)
            a[0].metric("Ventanas en exceso", n0(len(d2)), border=True)
            a[1].metric("Vehículos distintos", n0(d2["PLACA_VEHICULO"].nunique()), border=True)
            a[2].metric("Máximo", f"{numero_es(d2['VECES_TANQUE'].max(), 2)} veces el tanque", border=True)
            g1, g2 = st.columns(2)
            with g1:
                porcat = d2.groupby("CATEGORIA")["PLACA_VEHICULO"].nunique().reset_index(name="VEHICULOS")
                echarts_donut(porcat, "CATEGORIA", "VEHICULOS", "Vehículos", "Vehículos por categoría")
            with g2:
                topv = d2.groupby("PLACA_VEHICULO", as_index=False)["VECES_TANQUE"].max().sort_values("VECES_TANQUE", ascending=False).head(10)
                echarts_horizontal_bar(topv, "PLACA_VEHICULO", "VECES_TANQUE", "Veces el tanque", "Mayor acumulado en 24 h", color="#C62828")
            tabla(d2.head(200)[["PLACA_VEHICULO", "CI", "FECHA_HORA", "ESTACION", "CATEGORIA", "CAPACIDAD_TANQUE", "ACUM_24H", "VECES_TANQUE"]],
                  alt="Detalle de acumulados en 24 horas", column_config={"CAPACIDAD_TANQUE": "Tanque (L)", "ACUM_24H": "Acumulado 24 h (L)", "VECES_TANQUE": "Veces el tanque"})
            st.caption("Se muestran las 200 ventanas más graves.")

    # --- Indicador 3 ---
    with st.container(border=True):
        st.subheader("3. Concentración de compras en varios vehículos", icon=":material/groups:")
        explicacion("compradores que cargan en 2 o más vehículos distintos en un mismo mes, y cuántos litros compran en total.",
                    "detectar acaparamiento: un comprador con muchos vehículos y volúmenes altos se revisa contra el RUAT.")
        minveh = st.slider("Mínimo de vehículos distintos en el mes", 2, 5, 2, key="gd_minveh")
        d3 = num(svc.dash("CONCENTRACION", desde=desde, hasta=hasta, min_vehiculos=minveh), "VEHICULOS_USADOS", "LITROS", "NRO_VENTAS")
        if d3.empty:
            st.info("No hay compradores con ese número de vehículos en el periodo.", icon=":material/info:")
        else:
            a = st.columns(3)
            a[0].metric("Compradores distintos", n0(d3["CI"].nunique()), border=True)
            a[1].metric("Máximo de vehículos en un mes", n0(d3["VEHICULOS_USADOS"].max()), border=True)
            a[2].metric("Mayor volumen (mes)", f"{numero_es(d3['LITROS'].max(), 0)} L", border=True)
            top3 = d3.groupby(["CI", "PERSONA"], as_index=False)["LITROS"].sum().sort_values("LITROS", ascending=False).head(10)
            top3["PERSONA_CI"] = top3["PERSONA"] + " · " + top3["CI"].astype(str)
            echarts_horizontal_bar(top3, "PERSONA_CI", "LITROS", "Litros", "Compradores con más litros en varios vehículos", height=330)
            tabla(d3.head(200)[["MES", "CI", "PERSONA", "VEHICULOS_USADOS", "NRO_VENTAS", "LITROS"]], alt="Detalle de concentración de compras",
                  column_config={"VEHICULOS_USADOS": "Vehículos usados", "NRO_VENTAS": "Ventas", "LITROS": "Litros"})
            st.caption("Se muestran los 200 casos de mayor volumen.")

# ======================================================================
# BLOQUE 2 - Estaciones y control volumétrico
# ======================================================================
with tab2:
    # --- Indicador 4 ---
    with st.container(border=True):
        st.subheader("4. Balance volumétrico por estación", icon=":material/balance:")
        explicacion("diferencia entre lo que debería haber (inicial + recibido - vendido) y la existencia estimada, por estación y combustible. "
                    "El GNV se excluye porque se mide en m³.",
                    "auditar las estaciones con mayor diferencia: puede indicar combustible que salió sin venta o mediciones mal registradas.")
        d4 = num(svc.dash("BALANCE", id_estacion=id_est), "DESCUADRE", "DESCUADRE_PCT", "EXISTENCIA_ESTIMADA", "DESPACHADO", "VENDIDO", "EXISTENCIA_INICIAL")
        if d4.empty:
            st.info("Sin datos de balance para esta estación.", icon=":material/info:")
        else:
            a = st.columns(3)
            a[0].metric("Combinaciones estación-combustible", n0(len(d4)), border=True)
            a[1].metric("Con diferencia mayor a 100 L", n0((d4["DESCUADRE"].abs() > 100).sum()), border=True)
            a[2].metric("Mayor diferencia", f"{numero_es(d4['DESCUADRE'].abs().max(), 1)} L", border=True)
            t4 = d4.assign(ABS_DESCUADRE=d4["DESCUADRE"].abs(), ETIQUETA=d4["ESTACION"] + " · " + d4["COMBUSTIBLE"]).sort_values("ABS_DESCUADRE", ascending=False).head(10)
            echarts_horizontal_bar(t4, "ETIQUETA", "ABS_DESCUADRE", "Diferencia (L)", "Mayores diferencias de balance", color="#C62828", height=330)
            tabla(d4[["ESTACION", "DEPARTAMENTO", "COMBUSTIBLE", "EXISTENCIA_INICIAL", "DESPACHADO", "VENDIDO", "EXISTENCIA_ESTIMADA", "DESCUADRE", "DESCUADRE_PCT"]],
                  alt="Balance por estación y combustible", column_config={"EXISTENCIA_INICIAL": "Inicial", "DESPACHADO": "Recibido", "VENDIDO": "Vendido",
                  "EXISTENCIA_ESTIMADA": "Existencia estimada", "DESCUADRE": "Diferencia (L)", "DESCUADRE_PCT": "Diferencia (%)"})

    # --- Indicador 5 ---
    with st.container(border=True):
        st.subheader("5. Autonomía estimada de cada estación", icon=":material/hourglass_bottom:")
        explicacion("días que alcanza la existencia estimada al ritmo de venta de los últimos 30 días de datos. Crítico: menos de 3 días; alerta: menos de 7.",
                    "priorizar el reabastecimiento: se despacha primero a las estaciones críticas.")
        d5 = aut_all.copy()
        if d5.empty:
            st.info("Sin datos de autonomía.", icon=":material/info:")
        else:
            a = st.columns(3)
            a[0].metric("Críticas (< 3 días)", n0((d5["NIVEL"] == "CRITICO").sum()), border=True)
            a[1].metric("En alerta (< 7 días)", n0((d5["NIVEL"] == "ALERTA").sum()), border=True)
            a[2].metric("Normales", n0((d5["NIVEL"] == "NORMAL").sum()), border=True)
            t5 = d5.dropna(subset=["DIAS_AUTONOMIA"]).assign(ETIQUETA=lambda x: x["ESTACION"] + " · " + x["COMBUSTIBLE"]).sort_values("DIAS_AUTONOMIA").head(10)
            echarts_horizontal_bar(t5, "ETIQUETA", "DIAS_AUTONOMIA", "Días", "Menor autonomía (días)", color="#FF9900", height=330)
            tabla(d5.sort_values("DIAS_AUTONOMIA", na_position="last")[["ESTACION", "DEPARTAMENTO", "COMBUSTIBLE", "EXISTENCIA_ESTIMADA", "RITMO_DIARIO", "DIAS_AUTONOMIA", "NIVEL"]],
                  alt="Autonomía por estación y combustible", column_config={"EXISTENCIA_ESTIMADA": "Existencia (L)", "RITMO_DIARIO": "Venta diaria (L)",
                  "DIAS_AUTONOMIA": "Autonomía (días)", "NIVEL": "Nivel"})

    # --- Indicador 6 ---
    with st.container(border=True):
        st.subheader("6. Incremento inusual de ventas por estación", icon=":material/trending_up:")
        explicacion("ventas de los últimos 14 días frente a los 14 días previos. Inusual: más de 30% de aumento; caída: más de 30% de baja.",
                    "inspeccionar estaciones con aumentos fuertes (posible desvío o venta fuera de norma) o caídas (posible problema operativo).")
        d6 = num(per_all.copy(), "ULT_14", "PREV_14", "VARIACION_PCT")
        if d6.empty:
            st.info("Sin datos para esta estación.", icon=":material/info:")
        else:
            a = st.columns(3)
            a[0].metric("Inusuales (aumento > 30%)", n0((d6["NIVEL"] == "INUSUAL").sum()), border=True)
            a[1].metric("Con caída > 30%", n0((d6["NIVEL"] == "CAIDA").sum()), border=True)
            a[2].metric("Estaciones analizadas", n0(len(d6)), border=True)
            t6 = d6.dropna(subset=["VARIACION_PCT"]).sort_values("VARIACION_PCT", ascending=False).head(12)
            echarts_horizontal_bar(t6, "ESTACION", "VARIACION_PCT", "Variación %", "Mayor variación de ventas (14 días vs 14 previos)", height=360)
            tabla(d6.sort_values("VARIACION_PCT", ascending=False)[["ESTACION", "DEPARTAMENTO", "PREV_14", "ULT_14", "VARIACION_PCT", "NIVEL"]],
                  alt="Variación de ventas por estación", column_config={"PREV_14": "14 días previos (L)", "ULT_14": "Últimos 14 días (L)",
                  "VARIACION_PCT": "Variación (%)", "NIVEL": "Nivel"})

# ======================================================================
# BLOQUE 3 - Alertas y comportamiento sospechoso
# ======================================================================
with tab3:
    # --- Indicador 7 ---
    with st.container(border=True):
        st.subheader("7. Gestión de alertas y reincidencia", icon=":material/notifications:")
        explicacion("alertas pendientes, revisadas y descartadas en el periodo, y personas o placas con 3 o más alertas (reincidentes).",
                    "organizar la carga del supervisor y atender primero a los reincidentes.")
        d7 = num(ale_all.copy(), "ALERTAS_DE_LA_PERSONA", "ALERTAS_DE_LA_PLACA")
        if d7.empty:
            st.info("No hay alertas en el periodo con estos filtros.", icon=":material/info:")
        else:
            reinc_p = d7[d7["ALERTAS_DE_LA_PERSONA"] >= 3]["CI"].nunique()
            reinc_v = d7[d7["ALERTAS_DE_LA_PLACA"] >= 3]["PLACA_VEHICULO"].nunique()
            a = st.columns(5)
            a[0].metric("Alertas", n0(len(d7)), border=True)
            a[1].metric("Pendientes", n0((d7["ESTADO"] == "PENDIENTE").sum()), border=True)
            a[2].metric("Revisadas", n0((d7["ESTADO"] == "REVISADA").sum()), border=True)
            a[3].metric("Descartadas", n0((d7["ESTADO"] == "DESCARTADA").sum()), border=True)
            a[4].metric("Reincidentes", n0(reinc_p + reinc_v), border=True, help=f"{n0(reinc_p)} personas y {n0(reinc_v)} placas con 3 o más alertas.")
            g1, g2 = st.columns(2)
            with g1:
                porest = d7.groupby("ESTADO").size().reset_index(name="TOTAL")
                echarts_donut(porest, "ESTADO", "TOTAL", "Alertas", "Alertas por estado")
            with g2:
                portipo = d7.groupby("TIPO_ALERTA").size().reset_index(name="TOTAL").sort_values("TOTAL", ascending=False)
                echarts_horizontal_bar(portipo, "TIPO_ALERTA", "TOTAL", "Alertas", "Alertas por tipo", color="#FF9900")
            rp = (d7.dropna(subset=["CI"]).groupby("CI", as_index=False).size().rename(columns={"size": "ALERTAS"})
                  .query("ALERTAS >= 3").sort_values("ALERTAS", ascending=False).head(15))
            st.markdown("**Personas reincidentes (3 o más alertas)**")
            tabla(rp, alt="Personas reincidentes", column_config={"CI": "CI", "ALERTAS": "Alertas"}, vacio="No hay personas reincidentes en el periodo.")
            st.caption("Para atender las alertas use la pantalla «Alertas de Fiscalización».")

    # --- Indicador 8 ---
    with st.container(border=True):
        st.subheader("8. Comportamiento temporal de las alertas", icon=":material/schedule:")
        explicacion("en qué días de la semana y a qué horas se concentran las alertas por operaciones sospechosas.",
                    "reforzar el control (personal, cámaras, inspecciones) en los días y horarios de mayor concentración.")
        d8 = num(svc.dash("TEMPORAL", desde=desde, hasta=hasta), "DIA_SEMANA", "HORA", "ALERTAS")
        if d8.empty:
            st.info("No hay alertas en el periodo.", icon=":material/info:")
        else:
            g1, g2 = st.columns(2)
            with g1:
                ph = d8.groupby("HORA", as_index=False)["ALERTAS"].sum().assign(HORA_TXT=lambda x: x["HORA"].astype(int).astype(str).str.zfill(2) + ":00")
                echarts_simple_bar(ph, "HORA_TXT", "ALERTAS", "Alertas", "Alertas por hora del día")
            with g2:
                pd_ = d8.groupby("DIA_SEMANA", as_index=False)["ALERTAS"].sum().assign(DIA=lambda x: x["DIA_SEMANA"].astype(int).map(lambda i: DIAS[i - 1]))
                echarts_simple_bar(pd_, "DIA", "ALERTAS", "Alertas", "Alertas por día de la semana")
            pico = ph.sort_values("ALERTAS", ascending=False).iloc[0]
            st.caption(f"Hora con más alertas: **{pico['HORA_TXT']}** ({n0(pico['ALERTAS'])}). Se excluyen las alertas EXCESO_CONSUMO: se generan por lote y su hora es la de ejecución, no la de la operación.")

    # --- Indicador 9 ---
    with st.container(border=True):
        st.subheader("9. Abastecimiento cruzado (estaciones lejanas en poco tiempo)", icon=":material/alt_route:")
        explicacion("compras consecutivas de un mismo vehículo en estaciones a más de 30 km de distancia (en línea recta) con una velocidad necesaria mayor a 120 km/h.",
                    "sospecha de placa clonada o de uso fraudulento: se verifica con las estaciones y se solicita la revisión del vehículo.")
        d9 = num(cru_all.copy(), "KM", "HORAS", "VELOCIDAD_KMH")
        if d9.empty:
            st.info("No hay casos de abastecimiento cruzado con estos filtros.", icon=":material/info:")
        else:
            a = st.columns(3)
            a[0].metric("Casos", n0(len(d9)), border=True)
            a[1].metric("Vehículos distintos", n0(d9["PLACA_VEHICULO"].nunique()), border=True)
            a[2].metric("Mayor velocidad necesaria", f"{numero_es(d9['VELOCIDAD_KMH'].max(), 0)} km/h", border=True)
            top9 = d9.groupby("PLACA_VEHICULO").size().reset_index(name="CASOS").sort_values("CASOS", ascending=False).head(10)
            echarts_horizontal_bar(top9, "PLACA_VEHICULO", "CASOS", "Casos", "Vehículos con más casos de abastecimiento cruzado", color="#C62828", height=330)
            tabla(d9.head(200)[["PLACA_VEHICULO", "CI", "CATEGORIA", "FECHA_ANTERIOR", "ESTACION_ANTERIOR", "FECHA_ACTUAL", "ESTACION_ACTUAL", "KM", "HORAS", "VELOCIDAD_KMH"]],
                  alt="Detalle de abastecimiento cruzado", column_config={"FECHA_ANTERIOR": "Compra anterior", "ESTACION_ANTERIOR": "Estación anterior",
                  "FECHA_ACTUAL": "Compra actual", "ESTACION_ACTUAL": "Estación actual", "KM": "Distancia (km)", "HORAS": "Horas", "VELOCIDAD_KMH": "Velocidad (km/h)"})
            st.caption("Se muestran los 200 casos de mayor velocidad.")
