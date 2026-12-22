"""Surtidores y dispensadores de mi estación - ADMIN_ESTACION (búsqueda dinámica y CRUD).

El alcance (solo su estación) y las validaciones los aplica PKG_API; ver core/infra_panel.py.
"""

from __future__ import annotations

from core.db import DataService
from core.infra_panel import render_infra_panel
from core.ui import render_page_header, require_role

user = require_role(["ADMIN_ESTACION"])
svc = DataService()

est = svc.listar("ESTACIONES")
est_nombre = str(est.iloc[0]["NOMBRE"]) if not est.empty else "Mi estación"
render_page_header(
    "Surtidores y dispensadores",
    f"Infraestructura de {est_nombre}. Busque, cree, edite, inactive/active o elimine surtidores y dispensadores.",
    icon=":material/local_gas_station:",
)

render_infra_panel(svc, user, key="es_inf")
