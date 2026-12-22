"""Configuración global, roles y matriz de permisos del SICC - ANH Bolivia.

La matriz PERMISOS es la misma que aplica el paquete PL/SQL PKG_API en Oracle
(y que replica el motor del Modo Demo). La interfaz solo la usa para decidir
qué páginas mostrar; la seguridad real se valida en la base de datos.
"""

from __future__ import annotations

from dataclasses import dataclass

APP_NAME = "SICC · ANH Bolivia"
APP_SUBTITLE = "Sistema Integrado de Control de Combustibles"

DEPARTAMENTOS_BOLIVIA = [
    "La Paz",
    "Santa Cruz",
    "Cochabamba",
    "Oruro",
    "Potosí",
    "Chuquisaca",
    "Tarija",
    "Beni",
    "Pando",
]

GRUPOS_COMBUSTIBLE = ["LIQUIDO", "GAS"]
ESTADOS_GENERALES = ["ACTIVO", "INACTIVO"]
ESTADOS_USUARIO = ["ACTIVO", "BLOQUEADO", "INACTIVO"]
ESTADOS_ALERTA = ["PENDIENTE", "REVISADA", "DESCARTADA"]
UNIDADES_CISTERNA = ["LITRO", "M3"]

# Tipos de alerta que genera PKG_OPERACIONES.registrar_venta
TIPOS_ALERTA = [
    "SIN_HUELLA",
    "COMPRADOR_NO_PROPIETARIO",
    "CARGA_EXCEDE_TANQUE",
    "PROPIETARIO_NO_COINCIDE",
    "COMPRAS_SIMULTANEAS",
    "BIDON_TOPE_EXCEDIDO",
    "BIDON_NO_PERMITIDO",
]
TIPOS_ALERTA_CRITICOS = ["COMPRADOR_NO_PROPIETARIO", "CARGA_EXCEDE_TANQUE", "COMPRAS_SIMULTANEAS", "SIN_HUELLA"]


@dataclass(frozen=True)
class RoleInfo:
    code: str
    label: str
    description: str
    badge_color: str
    icon: str


ROLES: dict[str, RoleInfo] = {
    "ADMIN_SISTEMA": RoleInfo(
        code="ADMIN_SISTEMA",
        label="Administrador del Sistema (ANH)",
        description="Configura reglas, usuarios, personas, vehículos, estaciones y plantas. No registra ventas ni despachos ni ve la auditoría.",
        badge_color="green",
        icon=":material/admin_panel_settings:",
    ),
    "SUPERVISOR_ANH": RoleInfo(
        code="SUPERVISOR_ANH",
        label="Supervisor / Analista ANH",
        description="Fiscalización nacional: dashboards, alertas, consumos, auditoría y reportes. Solo lectura (puede marcar alertas).",
        badge_color="blue",
        icon=":material/policy:",
    ),
    "ADMIN_ESTACION": RoleInfo(
        code="ADMIN_ESTACION",
        label="Administrador de Estación",
        description="Gestión operativa de su estación: surtidores, dispensadores, existencias, ventas y alertas de su estación.",
        badge_color="violet",
        icon=":material/ev_station:",
    ),
    "CAJERO": RoleInfo(
        code="CAJERO",
        label="Cajero / Operador",
        description="Registra ventas en su estación y consulta únicamente las ventas que él mismo registró.",
        badge_color="orange",
        icon=":material/point_of_sale:",
    ),
    "RESP_DESPACHO": RoleInfo(
        code="RESP_DESPACHO",
        label="Responsable de Planta / Despacho",
        description="Registra despachos desde su planta, consulta sus despachos y las existencias de su planta.",
        badge_color="yellow",
        icon=":material/factory:",
    ),
    "AUDITOR": RoleInfo(
        code="AUDITOR",
        label="Auditor",
        description="Consulta la bitácora de auditoría (solo lectura). No ve ventas, personas ni reglas.",
        badge_color="red",
        icon=":material/security:",
    ),
}

ROLE_ORDER = [
    "ADMIN_SISTEMA",
    "SUPERVISOR_ANH",
    "ADMIN_ESTACION",
    "CAJERO",
    "RESP_DESPACHO",
    "AUDITOR",
]

# ----------------------------------------------------------------------
# Matriz de permisos (misma que valida PKG_API en Oracle)
# ----------------------------------------------------------------------
_CATALOGOS = {"COMBUSTIBLES", "TIPOS_VEHICULO", "TIPOS_SERVICIO"}

# Conjuntos de datos que cada rol puede leer. El alcance (su estación, su planta,
# "solo lo suyo") lo aplica la base de datos; aquí solo se declara el permiso.
LECTURA: dict[str, set[str]] = {
    "ADMIN_SISTEMA": _CATALOGOS
    | {
        "USUARIOS", "PERSONAS", "VEHICULOS", "RUAT", "ESTACIONES", "SURTIDORES", "DISPENSADORES",
        "PLANTAS", "EMPRESAS", "CONDUCTORES", "CISTERNAS", "REGLAS_CUPO", "REGLAS_PRECIO",
        "REGLAS_BIDON", "PRECIOS_DIARIOS", "VENTAS", "ALERTAS",
    },
    "SUPERVISOR_ANH": _CATALOGOS
    | {
        "ESTACIONES", "SURTIDORES", "DISPENSADORES", "PLANTAS", "REGLAS_CUPO", "REGLAS_PRECIO",
        "REGLAS_BIDON", "PRECIOS_DIARIOS", "VENTAS", "ALERTAS", "DESPACHOS", "EXISTENCIAS_SURTIDOR",
        "EXISTENCIAS_PLANTA", "AUDITORIA", "AUDITORIA_DETALLE",
    },
    "ADMIN_ESTACION": _CATALOGOS
    | {"ESTACIONES", "SURTIDORES", "DISPENSADORES", "EXISTENCIAS_SURTIDOR", "VENTAS", "ALERTAS"},
    "CAJERO": _CATALOGOS | {"ESTACIONES", "SURTIDORES", "DISPENSADORES", "VENTAS"},
    "RESP_DESPACHO": _CATALOGOS
    | {
        "PLANTAS", "ESTACIONES", "SURTIDORES", "DISPENSADORES", "EXISTENCIAS_SURTIDOR",
        "EXISTENCIAS_PLANTA", "EMPRESAS", "CONDUCTORES", "CISTERNAS", "DESPACHOS",
    },
    "AUDITOR": _CATALOGOS | {"AUDITORIA", "AUDITORIA_DETALLE"},
}

# Entidades que cada rol puede crear / modificar a través de PKG_API.guardar
ESCRITURA: dict[str, set[str]] = {
    "ADMIN_SISTEMA": {
        "PERSONA", "VEHICULO", "RUAT", "USUARIO", "ESTACION", "SURTIDOR", "DISPENSADOR", "PLANTA",
        "EMPRESA", "CONDUCTOR", "CISTERNA", "REGLA_CUPO", "REGLA_PRECIO", "REGLA_BIDON", "PRECIO_DIARIO",
    },
    "SUPERVISOR_ANH": {"ALERTA"},
    "ADMIN_ESTACION": {"SURTIDOR", "DISPENSADOR", "EXISTENCIA_SURTIDOR"},
    "CAJERO": set(),
    "RESP_DESPACHO": {"EXISTENCIA_PLANTA"},
    "AUDITOR": set(),
}

# Operaciones de negocio (procedimientos PKG_API -> PKG_OPERACIONES)
OPERACIONES: dict[str, set[str]] = {
    "ADMIN_SISTEMA": set(),
    "SUPERVISOR_ANH": {"CONSULTAR_CUPO"},
    "ADMIN_ESTACION": {"CONSULTAR_CUPO"},
    "CAJERO": {"REGISTRAR_VENTA", "COTIZAR_VENTA"},
    "RESP_DESPACHO": {"REGISTRAR_DESPACHO"},
    "AUDITOR": set(),
}


def can_read(role: str, dataset: str) -> bool:
    return dataset in LECTURA.get(role, set())


def can_write(role: str, entity: str) -> bool:
    return entity in ESCRITURA.get(role, set())


def can_operate(role: str, operation: str) -> bool:
    return operation in OPERACIONES.get(role, set())
