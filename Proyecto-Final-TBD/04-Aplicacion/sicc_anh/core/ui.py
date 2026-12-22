"""Componentes de UI reutilizables, control de privilegios y paginación para SICC."""

from __future__ import annotations

import math
import numbers
import unicodedata
from datetime import date, datetime
from typing import Any, Iterable

import numpy as np
import pandas as pd
import streamlit as st

from core.config import ROLES


def require_role(allowed_roles: Iterable[str]) -> dict:
    """Verifica sesión activa y principio de mínimo privilegio por rol."""
    user = st.session_state.get("auth_user")
    if not user:
        st.error("Sesión no iniciada. Por favor ingrese al sistema.", icon=":material/lock:")
        st.stop()
    if user.get("ROL") not in set(allowed_roles):
        st.error(
            "Acceso denegado por principio de mínimo privilegio. Su rol no tiene permisos para este módulo.",
            icon=":material/gavel:",
        )
        st.stop()
    return user


def render_connection_indicator() -> None:
    """Muestra el estado de conexión con Oracle Database o Modo Demo."""
    db_mode = st.session_state.get("db_mode", "DEMO")
    if db_mode == "ORACLE":
        st.badge("Telemetría Activa · Oracle FREEPDB1", icon=":material/check_circle:", color="green")
    else:
        st.badge("Modo Demo · Datos de prueba", icon=":material/database:", color="blue")


def render_page_header(title: str, subtitle: str, icon: str, show_conn: bool = False) -> None:
    """Encabezado limpio y legible para cada pantalla."""
    if show_conn:
        with st.container(border=True):
            col_title, col_badge = st.columns([3.5, 1.5], vertical_alignment="center")
            with col_title:
                st.subheader(title, icon=icon)
                st.caption(subtitle)
            with col_badge:
                with st.container(horizontal_alignment="right"):
                    render_connection_indicator()
    else:
        st.subheader(title, icon=icon)
        st.caption(subtitle)


def role_badge_markdown(role_code: str) -> str:
    info = ROLES.get(role_code)
    if not info:
        return role_code
    return f":{info.badge_color}-badge[{info.label}]"


def csv_download_button(
    df: pd.DataFrame,
    label: str,
    filename: str,
    key: str,
) -> None:
    """Botón estándar de exportación CSV con BOM UTF-8 para Excel."""
    csv_bytes = df.to_csv(index=False).encode("utf-8-sig")
    st.download_button(
        label=label,
        data=csv_bytes,
        file_name=filename,
        mime="text/csv",
        icon=":material/download:",
        key=key,
        width="content",
    )


# ----------------------------------------------------------------------
# Paleta (usada por insignias, CSS y gráficos). Ver .streamlit/config.toml.
# ----------------------------------------------------------------------
PALETA = {
    "primario": "#0066FF", "primario_hover": "#0052CC", "marino": "#0B192C", "celeste": "#00D2FF",
    "azul_suave": "#E5F0FF", "fondo": "#F0F4F8", "tarjeta": "#FFFFFF", "borde": "#DCE4EE",
    "texto": "#0B192C", "texto_sec": "#4A5D73", "ambar": "#FF9900",
}
# Semáforo (estados y alertas): (texto, fondo claro)
SEMAFORO = {
    "critico": ("#C62828", "#FDECEC"),
    "pendiente": ("#8A4B00", "#FFF4E0"),  # texto ámbar oscuro (AA) sobre ámbar claro; acento #FF9900
    "en_proceso": ("#0052CC", "#E5F0FF"),
    "correcto": ("#157A52", "#E6F4EC"),
    "inactivo": ("#4A5D73", "#EEF1F6"),
    "advertencia": ("#0B192C", "#FFF8DB"),
}
_COLOR_VALOR = {
    "PENDIENTE": "pendiente", "REVISADA": "correcto", "DESCARTADA": "inactivo",
    "ACTIVO": "correcto", "ACTIVA": "correcto", "INACTIVO": "inactivo", "INACTIVA": "inactivo", "BLOQUEADO": "critico",
    "EN_PROCESO": "en_proceso", "EN PROCESO": "en_proceso", "OK": "correcto", "REGISTRADO": "correcto", "PARCIAL": "pendiente", "RECHAZADA": "critico", "ERROR": "critico",
    "SUBVENCIONADO": "correcto", "INTERNACIONAL": "pendiente", "CERRADA": "inactivo",
    # tipos de alerta
    "CARGA_EXCEDE_TANQUE": "critico", "COMPRADOR_NO_PROPIETARIO": "critico", "COMPRAS_SIMULTANEAS": "critico",
    "SIN_HUELLA": "pendiente", "PROPIETARIO_NO_COINCIDE": "pendiente", "BIDON_TOPE_EXCEDIDO": "pendiente",
    "BIDON_NO_PERMITIDO": "advertencia",
}
_COLS_INSIGNIA = {"ESTADO", "ESTADO_SUBVENCION", "TIPO_ALERTA", "TIPO_PRECIO", "ESTADO_REGISTRO", "RESULTADO"}

# Encabezados legibles de las columnas que devuelve PKG_API.listar
ETIQUETAS: dict[str, str] = {
    "ID_VENTA": "N.º venta", "ID_ALERTA": "N.º alerta", "ID_DESPACHO": "N.º despacho", "ID_USUARIO": "N.º usuario",
    "ID_ESTACION": "N.º estación", "ID_PLANTA": "N.º planta", "ID_SURTIDOR": "N.º surtidor", "ID_DISPENSADOR": "N.º dispensador",
    "ID_REGLA_CUPO": "N.º regla", "ID_REGLA_PRECIO": "N.º regla", "ID_REGLA_BIDON": "N.º regla", "ID_REGLA": "N.º regla",
    "ID_RUAT": "N.º RUAT", "ID_EMPRESA": "N.º empresa", "ID_CONDUCTOR": "N.º conductor", "ID_COMBUSTIBLE": "N.º combustible",
    "ID_AUDITORIA": "N.º registro", "ID_AUDITORIA_VENTA": "N.º registro", "ID_AUDITORIA_DESPACHO": "N.º registro",
    "ID_AUDITORIA_REGLA": "N.º registro", "ID_REGISTRO_AFECTADO": "Registro afectado", "ID_EXISTENCIA": "N.º medición",
    "ID_EXISTENCIA_PLANTA": "N.º medición", "ID_PRECIO_DIARIO": "N.º precio",
    "FECHA_HORA": "Fecha y hora", "FECHA": "Fecha", "FECHA_INICIO": "Vigente desde", "FECHA_FIN": "Vigente hasta",
    "FECHA_REGISTRO": "Fecha de registro", "FECHA_ACTUALIZACION": "Última actualización", "FECHA_ULTIMO_ACCESO": "Último acceso",
    "FECHA_CREACION": "Creado", "FECHA_CAMBIO_CLAVE": "Cambio de contraseña", "DIA": "Día",
    "PLACA": "Placa", "PLACA_VEHICULO": "Placa", "PLACA_CISTERNA": "Placa cisterna", "CISTERNA_PLACA": "Cisterna",
    "CI": "CI", "CI_COMPRADOR": "CI comprador", "CI_PROPIETARIO": "CI propietario (RUAT)",
    "NOMBRE": "Nombre", "APELLIDO": "Apellido", "NOMBRE_COMPLETO": "Nombre completo", "NOMBRE_PERSONA": "Persona",
    "NOMBRE_USUARIO": "Usuario", "USUARIO": "Usuario", "NOMBRE_REGLA": "Regla", "PROPIETARIO": "Propietario",
    "TELEFONO": "Teléfono", "CORREO": "Correo", "DIRECCION": "Dirección", "CIUDAD": "Ciudad", "DEPARTAMENTO": "Departamento",
    "UBICACION": "Ubicación", "LATITUD": "Latitud", "LONGITUD": "Longitud", "NIT": "NIT", "LICENCIA": "Licencia",
    "ESTACION": "Estación", "PLANTA": "Planta", "SURTIDOR": "Surtidor", "SURTIDOR_DESTINO": "Surtidor destino",
    "DISPENSADOR": "Dispensador", "DISPENSADOR_LABEL": "Dispensador", "NUMERO_MANGUERA": "Manguera", "CODIGO": "Código",
    "EMPRESA": "Empresa", "CONDUCTOR": "Conductor", "CISTERNA": "Cisterna",
    "COMBUSTIBLE": "Combustible", "COMBUSTIBLES": "Combustibles", "GRUPO": "Grupo", "FAMILIA": "Familia", "UNIDAD": "Unidad",
    "UNIDAD_MEDIDA": "Unidad", "TIPO": "Tipo",
    "TIPO_VEHICULO": "Tipo de vehículo", "TIPO_SERVICIO": "Tipo de servicio", "MARCA": "Marca", "MODELO": "Modelo",
    "ANIO": "Año", "COLOR": "Color", "CILINDRADA": "Cilindrada", "CAPACIDAD_TANQUE": "Tanque (capacidad)",
    "CAPACIDAD_MAXIMA": "Capacidad máxima", "CAPACIDAD_MAXIMA_PLANTA": "Capacidad de la planta",
    "CAPACIDAD_COMBUSTIBLE": "Capacidad", "DISPENSADORES": "Dispensadores",
    "CANTIDAD": "Cantidad", "CANTIDAD_DISPONIBLE": "Disponible", "CANTIDAD_MAXIMA": "Cupo por periodo",
    "CANTIDAD_TOPE": "Tope por periodo", "CANTIDAD_SUBVENCIONADA": "Cantidad subvencionada", "CANTIDAD_MEDIDA": "Cantidad medida",
    "PERIODO_DIAS": "Periodo (días)", "PORCENTAJE": "Porcentaje", "TOTAL": "Total",
    "PRECIO_UNITARIO": "Precio unitario", "PRECIO_SUBVENCIONADO": "Precio subvencionado", "PRECIO": "Precio",
    "PRECIO_INTERNACIONAL_BS": "Precio internacional (Bs)", "PRECIO_INTERNACIONAL_USD": "Precio internacional (USD)",
    "TIPO_CAMBIO_DOLAR": "Tipo de cambio", "MONTO_TOTAL": "Monto", "MONTO": "Monto",
    "TIPO_PRECIO": "Tipo de precio", "HUELLA_VERIFICADA": "Huella", "TIENE_HUELLA": "Huella registrada", "ES_BIDON": "Bidón",
    "ES_REFERENCIA": "Referencia",
    "ESTADO": "Estado", "ESTADO_SUBVENCION": "Subvención", "ESTADO_REGISTRO": "Estado RUAT", "ROL": "Rol",
    "ASIGNACION": "Asignación", "INTENTOS_FALLIDOS": "Intentos fallidos",
    "TIPO_ALERTA": "Tipo de alerta", "DESCRIPCION": "Descripción", "ANCLA": "Referida a",
    "ACCION": "Acción", "MODULO": "Módulo", "DATOS_ANTERIORES": "Datos anteriores", "DATOS_NUEVOS": "Datos nuevos",
    "IP_ORIGEN": "IP de origen",
}

GUION = "—"


def _es_num(x: Any) -> bool:
    """Número real (int, float o tipos numpy), sin booleanos ni NaN."""
    if isinstance(x, (bool, np.bool_)) or not isinstance(x, (numbers.Real, np.number)):
        return False
    return not math.isnan(float(x))


def numero_es(x: Any, decimales: int = 2) -> str:
    """1234.5 -> '1.234,50' (separadores bolivianos)."""
    if not _es_num(x):
        return GUION
    txt = f"{float(x):,.{decimales}f}"
    return txt.replace(",", "§").replace(".", ",").replace("§", ".")


def bs(x: Any) -> str:
    """Monto en bolivianos: 'Bs 1.234,50'."""
    return GUION if not _es_num(x) else f"Bs {numero_es(x, 2)}"


def fecha_es(x: Any, con_hora: bool = True) -> str:
    if x is None or (isinstance(x, float) and math.isnan(x)) or x is pd.NaT:
        return GUION
    try:
        t = pd.Timestamp(x)
    except (ValueError, TypeError):
        return str(x)
    if pd.isna(t):
        return GUION
    if con_hora and (t.hour or t.minute or t.second):
        return t.strftime("%d/%m/%Y %H:%M")
    return t.strftime("%d/%m/%Y")


def _es_fecha(col: str, serie: pd.Series) -> bool:
    if pd.api.types.is_datetime64_any_dtype(serie):
        return True
    if col.startswith("FECHA") or col == "DIA":
        muestra = serie.dropna().head(5)
        return not muestra.empty and all(isinstance(v, (datetime, date, pd.Timestamp)) for v in muestra)
    return False


def _es_monto(col: str) -> bool:
    return col.startswith("MONTO") or col in {"PRECIO_UNITARIO", "PRECIO_SUBVENCIONADO", "PRECIO_INTERNACIONAL_BS", "PRECIO"}


def _estilo_insignia(valor: Any) -> str:
    clave = _COLOR_VALOR.get(str(valor).upper()) if valor is not None else None
    if not clave:
        return ""
    txt, fondo = SEMAFORO[clave]
    acento = {"pendiente": PALETA["ambar"], "en_proceso": PALETA["primario"]}.get(clave)
    borde = f" box-shadow: inset 3px 0 0 {acento};" if acento else ""
    return f"color: {txt}; background-color: {fondo}; font-weight: 600;{borde}"


def _formateador(col: str, serie: pd.Series) -> Any:
    """Función de presentación de una columna según su nombre y tipo."""
    c = str(col)
    if _es_fecha(c, serie):
        return lambda v: fecha_es(v)
    if pd.api.types.is_bool_dtype(serie) or c in {"ES_BIDON", "HUELLA_VERIFICADA", "TIENE_HUELLA", "ES_REFERENCIA"}:
        return lambda v: GUION if v is None or (isinstance(v, float) and math.isnan(v)) else ("Sí" if bool(v) else "No")
    if _es_monto(c) and pd.api.types.is_numeric_dtype(serie):
        return bs
    if pd.api.types.is_numeric_dtype(serie):
        no_nulos = serie.dropna()
        entero = no_nulos.empty or bool((no_nulos == no_nulos.round(0)).all())
        if c.startswith("ID_") or c in {"ANIO", "PERIODO_DIAS", "INTENTOS_FALLIDOS", "TOTAL", "DISPENSADORES"}:
            return lambda v: GUION if not _es_num(v) else str(int(v))
        if c == "PRECIO_INTERNACIONAL_USD":
            return lambda v: numero_es(v, 4)
        return (lambda v: numero_es(v, 0)) if entero else (lambda v: numero_es(v, 2))
    return lambda v: GUION if v is None or (isinstance(v, float) and math.isnan(v)) or str(v).strip() in ("", "None", "nan", "NaT", "<NA>") else v


def estilizar(df: pd.DataFrame, omitir: Iterable[str] = ()) -> Any:
    """Formato de presentación (no cambia los datos): '—' en vacíos, fechas DD/MM/AAAA HH:MM, montos 'Bs 1.234,50',
    números con separadores bolivianos, Sí/No en indicadores e insignias de color en estados y tipos de alerta."""
    omitir = set(omitir)
    fmt = {col: _formateador(col, df[col]) for col in df.columns if col not in omitir}
    sty = df.style.format(fmt, na_rep=GUION)
    cols_ins = [c for c in df.columns if str(c) in _COLS_INSIGNIA]
    if cols_ins:
        sty = sty.map(_estilo_insignia, subset=cols_ins)
    return sty


def tabla(
    df: pd.DataFrame,
    *,
    key: str | None = None,
    alt: str | None = None,
    column_config: dict[str, Any] | None = None,
    seleccion: str | None = None,
    height: Any = "auto",
    vacio: str = "No hay datos para mostrar.",
    **extra: Any,
) -> Any:
    """st.dataframe con encabezados en español y formato boliviano. seleccion: None, 'single-row' o 'multi-row'
    (casillas a la izquierda). Si no hay filas muestra un mensaje en vez de una tabla vacía."""
    if df is None or df.empty:
        sin_resultados(vacio)
        return None
    cfg: dict[str, Any] = {c: ETIQUETAS[str(c)] for c in df.columns if str(c) in ETIQUETAS}
    cfg.update(column_config or {})
    kwargs: dict[str, Any] = {"hide_index": True, "column_config": cfg, "height": height}
    kwargs.update({k: v for k, v in extra.items() if k != "hide_index"})
    if alt:
        kwargs["alt"] = alt
    if seleccion:
        kwargs.update(on_select="rerun", selection_mode=seleccion)
    if key:
        kwargs["key"] = key
    # columnas con un tipo propio (barra de progreso, fecha, casilla...) conservan su formato de Streamlit
    propias = [c for c, v in (column_config or {}).items() if not isinstance(v, str) and v is not None]
    datos = df.reset_index(drop=True).copy()
    # Streamlit pinta las celdas nulas como «None» aunque el Styler diga otra cosa: las columnas con vacíos
    # se pasan ya formateadas como texto (con «—» en los vacíos).
    for c in datos.columns:
        if c not in propias and datos[c].isna().any():
            datos[c] = datos[c].map(_formateador(c, datos[c])).astype("object").where(datos[c].notna(), GUION).astype(str)
    return st.dataframe(estilizar(datos, omitir=propias), **kwargs)


def filas_seleccionadas(evento: Any, vista: pd.DataFrame) -> pd.DataFrame:
    """Filas marcadas (casillas) de una tabla mostrada con tabla(..., seleccion=...)."""
    try:
        filas = list(evento.selection.rows)
    except AttributeError:
        return vista.iloc[0:0]
    filas = [i for i in filas if i < len(vista)]
    return vista.iloc[filas]


def sin_resultados(texto: str = "No se encontraron resultados con esos filtros. Pruebe con otra búsqueda.") -> None:
    st.info(texto, icon=":material/search_off:")


def conteo(n: int, total: int | None = None, nombre: str = "resultados") -> None:
    """Muestra siempre 'N resultados' (y el total si hay filtro)."""
    txt = f"**{n:,}** {nombre}".replace(",", ".")
    if total is not None and total != n:
        txt += f" de {total:,}".replace(",", ".")
    st.caption(txt)


def buscador(label: str, placeholder: str, key: str, help: str | None = None) -> str:
    """Búsqueda en vivo (se aplica al escribir; sin distinguir mayúsculas ni tildes)."""
    return st.text_input(label, placeholder=placeholder, icon=":material/search:", key=key, help=help or
                         "Escriba una o varias palabras; no distingue mayúsculas ni tildes.")


def _sin_tildes(texto: str) -> str:
    return "".join(c for c in unicodedata.normalize("NFD", texto) if unicodedata.category(c) != "Mn")


def filtrar_texto(df: pd.DataFrame, termino: str, columnas: Iterable[str]) -> pd.DataFrame:
    """Filtro de búsqueda de la interfaz: deja las filas en que alguna columna contiene el texto
    (sin distinguir mayúsculas ni tildes).

    Varias palabras separadas por espacio deben aparecer todas (en cualquier columna). Solo filtra lo que ya
    devolvió PKG_API.listar; no reemplaza el alcance por rol que aplica la base de datos.
    """
    palabras = [_sin_tildes(p) for p in str(termino or "").strip().lower().split() if p]
    cols = [c for c in columnas if c in df.columns]
    if not palabras or not cols or df.empty:
        return df
    texto = df[cols].astype("string").fillna("").agg(" ".join, axis=1).str.lower().map(_sin_tildes)
    mask = pd.Series(True, index=df.index)
    for p in palabras:
        mask &= texto.str.contains(p, regex=False)
    return df[mask]


TAMANOS_PAGINA = [10, 25, 50, 100]


def _firma(df: pd.DataFrame) -> int:
    try:
        return int(pd.util.hash_pandas_object(df.astype("string"), index=False).sum()) ^ len(df)
    except Exception:
        return len(df)


def paginate_dataframe(
    df: pd.DataFrame,
    key_prefix: str,
    page_size: int = 25,
) -> pd.DataFrame:
    """Pagina un DataFrame. El usuario elige filas por página (10/25/50/100); al cambiar el filtro vuelve a la página 1."""
    total = len(df)
    if total == 0:
        return df

    size_key = f"{key_prefix}_psize"
    if size_key not in st.session_state:
        st.session_state[size_key] = min(TAMANOS_PAGINA, key=lambda t: abs(t - page_size))
    page_key = f"{key_prefix}_page"
    firma_key = f"{key_prefix}_firma"
    firma = (_firma(df), st.session_state[size_key])
    if st.session_state.get(firma_key) != firma:   # filtro (o tamaño) distinto -> página 1
        st.session_state[firma_key] = firma
        st.session_state[page_key] = 1

    size = int(st.session_state[size_key])
    total_pages = max(1, math.ceil(total / size))
    if st.session_state.get(page_key, 1) > total_pages:
        st.session_state[page_key] = total_pages
    st.session_state.setdefault(page_key, 1)

    col_info, col_size, col_ctrl = st.columns([3, 1.1, 1.1], vertical_alignment="center")
    with col_size:
        st.selectbox("Filas por página", TAMANOS_PAGINA, key=size_key, label_visibility="collapsed",
                     format_func=lambda n: f"{n} por página")
    with col_ctrl:
        if total_pages > 1:
            selected_page = st.number_input("Página", min_value=1, max_value=total_pages, step=1, key=page_key,
                                            label_visibility="collapsed", help="Página")
        else:
            selected_page = 1
    with col_info:
        start_idx = (int(selected_page) - 1) * size
        end_idx = min(start_idx + size, total)
        st.caption(f"Mostrando {start_idx + 1}–{end_idx} de {total:,} (página {int(selected_page)} de {total_pages})".replace(",", "."))

    start_i = (int(selected_page) - 1) * size
    return df.iloc[start_i : start_i + size].copy()


# ----------------------------------------------------------------------
# Mensajes y confirmaciones
# ----------------------------------------------------------------------
def aviso(ok: bool, msg: str, toast: bool = True) -> None:
    """Resultado de una acción: verde si salió bien, rojo si no (y un toast breve)."""
    if ok:
        st.success(msg, icon=":material/check_circle:")
        if toast:
            st.toast(msg, icon=":material/check_circle:")
    else:
        st.error(msg, icon=":material/error:")


def flash(key: str, ok: bool, msg: str) -> None:
    """Guarda un mensaje para mostrarlo después de st.rerun()."""
    st.session_state[f"{key}_flash"] = (ok, msg)


def mostrar_flash(key: str) -> None:
    m = st.session_state.pop(f"{key}_flash", None)
    if m:
        aviso(*m)


def resultado(key: str, ok: bool, msg: str) -> None:
    """Tras guardar: si salió bien, guarda el mensaje y recarga (se muestra con mostrar_flash); si no, muestra el error."""
    if ok:
        flash(key, ok, msg)
        st.rerun()
    aviso(ok, msg)


# ----------------------------------------------------------------------
# Estilo global (paleta azul, tema claro). Se aplica una vez por ejecución desde streamlit_app.py.
# ----------------------------------------------------------------------
_CSS = """
<style>
:root {{
  --sicc-primario: {primario}; --sicc-hover: {primario_hover}; --sicc-marino: {marino}; --sicc-celeste: {celeste};
  --sicc-suave: {azul_suave}; --sicc-fondo: {fondo}; --sicc-tarjeta: {tarjeta}; --sicc-borde: {borde};
  --sicc-texto: {texto}; --sicc-texto-sec: {texto_sec}; --sicc-ambar: {ambar};
}}
.stApp {{ background: var(--sicc-fondo); }}
h1, h2, h3, h4 {{ color: var(--sicc-marino); letter-spacing: -0.01em; }}
/* Texto secundario sin transparencia: contraste ≥ 4,5:1 sobre fondo claro */
[data-testid="stCaptionContainer"] {{ opacity: 1 !important; }}
[data-testid="stCaptionContainer"], [data-testid="stCaptionContainer"] p {{ color: var(--sicc-texto-sec); }}

/* Tarjetas: contenedores con borde, métricas, tablas y expanders */
[data-testid="stVerticalBlockBorderWrapper"], [data-testid="stLayoutWrapper"] > div[style*="border"],
[data-testid="stMetric"], [data-testid="stExpander"] details {{
  background: var(--sicc-tarjeta); border-color: var(--sicc-borde) !important; border-radius: 12px;
  box-shadow: 0 1px 3px rgba(11, 25, 44, 0.06);
}}
[data-testid="stMetric"] {{ padding: 0.75rem 1rem; }}
[data-testid="stMetricValue"] {{ color: var(--sicc-marino); }}
[data-testid="stDataFrame"] {{ border-radius: 10px; overflow: hidden; }}

/* Botones */
.stButton button[kind="primary"], .stFormSubmitButton button[kind="primaryFormSubmit"], .stDownloadButton button[kind="primary"] {{
  background: var(--sicc-primario); border-color: var(--sicc-primario); color: #FFFFFF;
}}
.stButton button[kind="primary"]:hover, .stFormSubmitButton button[kind="primaryFormSubmit"]:hover {{
  background: var(--sicc-hover); border-color: var(--sicc-hover); color: #FFFFFF;
}}
.stButton button[kind="secondary"]:hover {{ border-color: var(--sicc-primario); color: var(--sicc-primario); }}

/* Pestañas: línea inferior celeste en la activa */
[data-baseweb="tab-highlight"] {{ background-color: var(--sicc-celeste) !important; height: 3px; }}
[data-baseweb="tab-border"] {{ background-color: var(--sicc-borde) !important; }}
button[data-baseweb="tab"][aria-selected="true"] p {{ color: var(--sicc-marino); font-weight: 600; }}

/* Cabecera institucional: azul marino con texto blanco */
.st-key-sicc_header {{
  background: var(--sicc-marino); border-radius: 12px; padding: 0.85rem 1.1rem;
  box-shadow: 0 2px 10px rgba(11, 25, 44, 0.18);
}}
.st-key-sicc_header p, .st-key-sicc_header span, .st-key-sicc_header strong, .st-key-sicc_header code {{ color: #FFFFFF !important; }}
.st-key-sicc_header code {{ background: rgba(255, 255, 255, 0.12); }}
.st-key-sicc_header .stMarkdownBadge, .st-key-sicc_header .stMarkdownBadge * {{ color: var(--sicc-primario) !important; }}
.st-key-sicc_header [data-testid="stCaptionContainer"] p {{ color: var(--sicc-suave) !important; }}
.st-key-sicc_header [data-testid="stVerticalBlockBorderWrapper"], .st-key-sicc_session {{
  background: rgba(255, 255, 255, 0.06) !important; border: 1px solid rgba(0, 210, 255, 0.55) !important;
  border-radius: 10px; box-shadow: none; padding: 0.4rem 0.7rem;
}}
.st-key-sicc_header .stButton button {{ background: transparent; color: #FFFFFF; border: 1px solid var(--sicc-celeste); }}
.st-key-sicc_header .stButton button:hover {{ background: var(--sicc-celeste); color: var(--sicc-marino); }}
.st-key-sicc_header .stButton button p {{ color: inherit !important; }}

/* Menú superior: la página activa con línea celeste */
.st-key-sicc_nav {{ border-bottom: 1px solid var(--sicc-borde); padding-bottom: 0.35rem; }}
.st-key-sicc_nav .stButton button {{ border-radius: 10px 10px 0 0; }}
.st-key-sicc_nav .stButton button[kind="primary"] {{ box-shadow: inset 0 -3px 0 var(--sicc-celeste); }}
.st-key-sicc_nav .stButton button[kind="secondary"] {{ background: transparent; border-color: transparent; color: var(--sicc-texto); }}
.st-key-sicc_nav .stButton button[kind="secondary"]:hover {{ background: var(--sicc-suave); color: var(--sicc-primario); }}

/* Celular (pantallas angostas): tarjetas, cabecera y títulos más compactos */
@media (max-width: 640px) {{
  [data-testid="stMetric"] {{ padding: 0.45rem 0.8rem; }}
  [data-testid="stMetricValue"] {{ font-size: 1.55rem !important; }}
  [data-testid="stMetricValue"] > div {{ font-size: 1.55rem !important; }}
  .st-key-sicc_header {{ padding: 0.6rem 0.75rem; }}
  .st-key-sicc_header [data-testid="stImage"] img {{ max-width: 150px; }}
  .st-key-sicc_session {{ padding: 0.3rem 0.55rem; }}
  .st-key-sicc_nav .stButton button {{ padding: 0.25rem 0.6rem; min-height: 2.1rem; }}
  h1 {{ font-size: 1.6rem !important; }}
  h2 {{ font-size: 1.3rem !important; }}
  h3 {{ font-size: 1.12rem !important; }}
  [data-testid="stVerticalBlock"] {{ gap: 0.6rem; }}
}}

/* Foco visible en filtros, búsquedas y controles: borde azul + anillo cian */
[data-baseweb="input"]:focus-within, [data-baseweb="select"] > div:focus-within, [data-baseweb="textarea"]:focus-within {{
  border-color: var(--sicc-primario) !important; box-shadow: 0 0 0 2px rgba(0, 210, 255, 0.35) !important;
}}
.stButton button:focus-visible, .stFormSubmitButton button:focus-visible, .stDownloadButton button:focus-visible {{
  outline: 2px solid var(--sicc-celeste); outline-offset: 2px;
}}
/* Encabezados de tablas sobrios */
[data-testid="stTable"] th {{ background: var(--sicc-fondo); color: var(--sicc-marino); font-weight: 600; }}
/* Acciones destructivas (botones con key que contiene "eliminar"/"borrar"): contenidas, sin relleno */
[class*="st-key-"][class*="eliminar"] button, [class*="st-key-"][class*="borrar"] button {{
  background: #FFFFFF !important; color: #C62828 !important; border: 1px solid #E8B4B4 !important;
}}
[class*="st-key-"][class*="eliminar"] button:hover, [class*="st-key-"][class*="borrar"] button:hover {{
  background: #FDECEC !important; border-color: #C62828 !important;
}}
/* Alertas de advertencia de Streamlit con acento ámbar */
[data-testid="stAlertContentWarning"] {{ border-left: 4px solid var(--sicc-ambar); }}

/* Selección en tablas y multiselect */
[data-baseweb="tag"] {{ background-color: var(--sicc-suave) !important; color: var(--sicc-marino) !important; }}
[data-baseweb="tag"] span {{ color: var(--sicc-marino) !important; }}
</style>
"""


def aplicar_estilos() -> None:
    st.html(_CSS.format(**PALETA))
