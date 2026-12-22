"""Gráficos ECharts estandarizados (tema claro, paleta azul) para los dashboards SICC - ANH."""

from __future__ import annotations

import pandas as pd
import streamlit as st

# Paleta de gráficos, en este orden. Subvencionado = azul; Internacional = naranja.
COLORES_GRAFICO = ["#0066FF", "#FF9900", "#00D2FF", "#0B192C", "#6FA8FF", "#157A52", "#4A5D73"]
COLOR_SUBVENCIONADO = "#0066FF"
COLOR_INTERNACIONAL = "#FF9900"
_COLOR_CATEGORIA = {"SUBVENCIONADO": COLOR_SUBVENCIONADO, "INTERNACIONAL": COLOR_INTERNACIONAL}
_TEXTO, _TEXTO_SEC, _BORDE = "#0B192C", "#4A5D73", "#DCE4EE"
_EJES = {"axisLabel": {"color": _TEXTO_SEC}, "axisLine": {"lineStyle": {"color": _BORDE}}, "splitLine": {"lineStyle": {"color": "#E5F0FF"}}}


def _base(spec: dict) -> dict:
    """Tipografía y ejes en la paleta (texto principal/secundario, bordes suaves)."""
    spec.setdefault("textStyle", {"color": _TEXTO, "fontFamily": "sans-serif"})
    for eje in ("xAxis", "yAxis"):
        if isinstance(spec.get(eje), dict):
            spec[eje] = {**_EJES, **spec[eje]}
    if "legend" in spec:
        spec["legend"] = {"textStyle": {"color": _TEXTO_SEC}, **spec["legend"]}
    return spec


def echarts_daily_line(
    df: pd.DataFrame,
    x_col: str,
    y_col: str,
    series_name: str,
    alt: str,
    color: str = COLORES_GRAFICO[0],
    height: int = 310,
    unit: str = "",
) -> None:
    """Gráfico de línea temporal con dataZoom integrado."""
    if df.empty:
        st.info("Sin datos disponibles para el periodo seleccionado.", icon=":material/info:")
        return
    plot_df = df.copy()
    plot_df[x_col] = plot_df[x_col].astype(str)
    spec = {
        "color": [color],
        "tooltip": {"trigger": "axis", "valueFormatter": f"%.1f {unit}".strip() if unit else "%.1f"},
        "legend": {"top": 0},
        "grid": {"left": "3%", "right": "4%", "bottom": "18%", "containLabel": True},
        "dataset": {"source": plot_df[[x_col, y_col]]},
        "xAxis": {"type": "category", "boundaryGap": False},
        "yAxis": {"type": "value"},
        "dataZoom": [{"type": "inside"}, {"type": "slider", "height": 18, "bottom": 4}],
        "series": [
            {
                "name": series_name,
                "type": "line",
                "smooth": True,
                "areaStyle": {"opacity": 0.16},
                "encode": {"x": x_col, "y": y_col},
            }
        ],
    }
    st.echarts_chart(_base(spec), height=height, alt=alt)


def echarts_horizontal_bar(
    df: pd.DataFrame,
    category_col: str,
    value_col: str,
    series_name: str,
    alt: str,
    color: str = COLORES_GRAFICO[0],
    height: int = 310,
) -> None:
    """Ranking horizontal de barras ordenado."""
    if df.empty:
        st.info("Sin datos para mostrar el ranking.", icon=":material/info:")
        return
    plot_df = df.sort_values(value_col, ascending=True).copy()
    plot_df[category_col] = plot_df[category_col].astype(str)
    spec = {
        "color": [color],
        "tooltip": {"trigger": "axis", "axisPointer": {"type": "shadow"}},
        "grid": {"left": "3%", "right": "6%", "bottom": "6%", "top": "8%", "containLabel": True},
        "dataset": {"source": plot_df[[category_col, value_col]]},
        "xAxis": {"type": "value"},
        "yAxis": {"type": "category"},
        "series": [
            {
                "name": series_name,
                "type": "bar",
                "barMaxWidth": 22,
                "itemStyle": {"borderRadius": [0, 4, 4, 0]},
                "encode": {"x": value_col, "y": category_col},
            }
        ],
    }
    st.echarts_chart(_base(spec), height=height, alt=alt)


def echarts_stacked_bar(
    df: pd.DataFrame,
    category_col: str,
    series_cols: list[tuple[str, str, str]],
    alt: str,
    height: int = 320,
) -> None:
    """Barras apiladas (ej. Subsidiado vs Internacional por estación)."""
    if df.empty:
        st.info("Sin datos disponibles para comparar.", icon=":material/info:")
        return
    plot_df = df.copy()
    plot_df[category_col] = plot_df[category_col].astype(str)
    cols_to_send = [category_col] + [c for c, _, _ in series_cols]
    spec = {
        "color": [clr for _, _, clr in series_cols],
        "tooltip": {"trigger": "axis", "axisPointer": {"type": "shadow"}},
        "legend": {"top": 0},
        "grid": {"left": "3%", "right": "4%", "bottom": "10%", "containLabel": True},
        "dataset": {"source": plot_df[cols_to_send]},
        "xAxis": {"type": "category", "axisLabel": {"interval": 0, "rotate": 12}},
        "yAxis": {"type": "value"},
        "series": [
            {
                "name": label,
                "type": "bar",
                "stack": "total",
                "barMaxWidth": 34,
                "encode": {"x": category_col, "y": col},
            }
            for col, label, _ in series_cols
        ],
    }
    st.echarts_chart(_base(spec), height=height, alt=alt)


def echarts_simple_bar(
    df: pd.DataFrame,
    category_col: str,
    value_col: str,
    series_name: str,
    alt: str,
    color: str = COLORES_GRAFICO[0],
    height: int = 300,
) -> None:
    """Gráfico de barras verticales estándar."""
    if df.empty:
        st.info("Sin datos disponibles.", icon=":material/info:")
        return
    plot_df = df.copy()
    plot_df[category_col] = plot_df[category_col].astype(str)
    spec = {
        "color": [color],
        "tooltip": {"trigger": "axis", "axisPointer": {"type": "shadow"}},
        "grid": {"left": "3%", "right": "4%", "bottom": "10%", "top": "10%", "containLabel": True},
        "dataset": {"source": plot_df[[category_col, value_col]]},
        "xAxis": {"type": "category", "axisLabel": {"interval": 0, "rotate": 10}},
        "yAxis": {"type": "value"},
        "series": [
            {
                "name": series_name,
                "type": "bar",
                "barMaxWidth": 34,
                "itemStyle": {"borderRadius": [4, 4, 0, 0]},
                "encode": {"x": category_col, "y": value_col},
            }
        ],
    }
    st.echarts_chart(_base(spec), height=height, alt=alt)


def echarts_donut(
    df: pd.DataFrame,
    name_col: str,
    value_col: str,
    series_name: str,
    alt: str,
    height: int = 300,
) -> None:
    """Gráfico tipo torta / dona para distribución por categorías."""
    if df.empty:
        st.info("Sin datos disponibles para distribución.", icon=":material/info:")
        return
    plot_df = df.copy()
    plot_df[name_col] = plot_df[name_col].astype(str)
    datos = []
    for i, (nombre, valor) in enumerate(zip(plot_df[name_col], plot_df[value_col])):
        color = _COLOR_CATEGORIA.get(nombre.upper(), COLORES_GRAFICO[i % len(COLORES_GRAFICO)])
        datos.append({"name": nombre, "value": float(valor), "itemStyle": {"color": color}})
    spec = {
        "tooltip": {"trigger": "item"},
        "legend": {"bottom": 0, "type": "scroll"},
        "series": [
            {
                "name": series_name,
                "type": "pie",
                "radius": ["42%", "70%"],
                "center": ["50%", "44%"],
                "label": {"show": False},
                "itemStyle": {"borderColor": "#FFFFFF", "borderWidth": 2},
                "data": datos,
            }
        ],
    }
    st.echarts_chart(_base(spec), height=height, alt=alt)
