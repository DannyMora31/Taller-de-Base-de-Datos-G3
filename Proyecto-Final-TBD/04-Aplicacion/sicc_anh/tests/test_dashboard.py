"""Prueba del dashboard gerencial con datos simulados (sin Oracle)."""

from __future__ import annotations

import os, sys
from pathlib import Path
import numpy as np, pandas as pd
ROOT = Path(__file__).resolve().parent.parent; sys.path.insert(0, str(ROOT))
from streamlit.testing.v1 import AppTest

import core.db as db

rng = np.random.default_rng(1)
def f(ind, **k):
    n = 30
    if ind == "VENTAS_PERIODO":
        return pd.DataFrame({"ID_ESTACION":range(1,8),"ESTACION":[f"EST {i}" for i in range(1,8)],"DEPARTAMENTO":"LP","FECHA_CORTE":pd.Timestamp("2026-12-14"),
          "ULT_14":rng.random(7)*1000,"PREV_14":rng.random(7)*1000,"VARIACION_PCT":rng.random(7)*60-20,"NIVEL":["INUSUAL","CAIDA","NORMAL","NORMAL","NORMAL","NORMAL","NORMAL"]})
    if ind == "BALANCE":
        return pd.DataFrame({"ID_ESTACION":[1,1,2],"ESTACION":["EST 1","EST 1","EST 2"],"DEPARTAMENTO":"LP","ID_COMBUSTIBLE":[1,4,1],"COMBUSTIBLE":["GASOLINA NORMAL","DIESEL","GASOLINA NORMAL"],
          "EXISTENCIA_INICIAL":[1000.,2000,3000],"DESPACHADO":[500.,500,500],"VENDIDO":[300.,200,100],"EXISTENCIA_ESTIMADA":[1200.,2300,3400],"DESCUADRE":[-5.,200,913],"DESCUADRE_PCT":[-0.3,8,26]})
    if ind == "AUTONOMIA":
        return pd.DataFrame({"ID_ESTACION":[1,2,3],"ESTACION":["EST 1","EST 2","EST 3"],"DEPARTAMENTO":"LP","ID_COMBUSTIBLE":1,"COMBUSTIBLE":"GASOLINA NORMAL",
          "EXISTENCIA_ESTIMADA":[10.,500,9000],"LITROS_30D":[300.,300,300],"RITMO_DIARIO":[10.,10,10],"DIAS_AUTONOMIA":[1.,50,900],"NIVEL":["CRITICO","NORMAL","NORMAL"]})
    if ind == "ALERTAS":
        return pd.DataFrame({"ID_ALERTA":range(1,11),"TIPO_ALERTA":["SIN_HUELLA"]*5+["CARGA_EXCEDE_TANQUE"]*5,"ESTADO":["PENDIENTE"]*8+["REVISADA"]*2,
          "FECHA_HORA":pd.Timestamp("2026-12-01"),"CI":["1"]*4+["2"]*6,"PLACA_VEHICULO":None,"ID_ESTACION":1,"ESTACION":"EST 1","ALERTAS_DE_LA_PERSONA":[4]*4+[6]*6,"ALERTAS_DE_LA_PLACA":[None]*10})
    if ind == "CRUZADO":
        return pd.DataFrame({"PLACA_VEHICULO":["A","A","B"],"CI":"1","CATEGORIA":"AUTO","ID_TIPO_VEHICULO":1,"FECHA_ANTERIOR":pd.Timestamp("2026-12-01 10:00"),"FECHA_ACTUAL":pd.Timestamp("2026-12-01 11:00"),
          "ID_ESTACION_ANTERIOR":1,"ESTACION_ANTERIOR":"E1","ID_ESTACION_ACTUAL":2,"ESTACION_ACTUAL":"E2","KM":[100.,200,300],"HORAS":[0.5,1,1],"VELOCIDAD_KMH":[200.,200,300]})
    if ind == "ACUM_24H":
        return pd.DataFrame({"PLACA_VEHICULO":["A","B"],"CI":"1","FECHA_HORA":pd.Timestamp("2026-12-01"),"ID_ESTACION":1,"ESTACION":"E1","DEPARTAMENTO":"LP","ID_TIPO_VEHICULO":1,"CATEGORIA":"AUTO","CAPACIDAD_TANQUE":50.,"ACUM_24H":[120.,150],"VECES_TANQUE":[2.4,3.0]})
    if ind == "CONSUMO_EXCESO":
        return pd.DataFrame({"CI":["1","2"],"PERSONA":["A*** B***","C*** D***"],"GRUPO":"LIQUIDO","BLOQUE_DESDE":pd.Timestamp("2026-12-01"),"BLOQUE_HASTA":pd.Timestamp("2026-12-07"),"CUPO_ESPERADO":40.,"CONSUMO_REAL_TOTAL":[100.,200],"DIFERENCIA":[60.,160],"PCT_DEL_CUPO":[250.,500]})
    if ind == "CONCENTRACION":
        return pd.DataFrame({"MES":pd.Timestamp("2026-12-01"),"CI":["1","2"],"PERSONA":["A*** B***","C*** D***"],"VEHICULOS_USADOS":[2,3],"NRO_VENTAS":[5,8],"LITROS":[300.,500]})
    if ind == "TEMPORAL":
        return pd.DataFrame({"DIA":pd.Timestamp("2026-12-01"),"DIA_SEMANA":[2,2,3],"HORA":[8,9,10],"TIPO_ALERTA":"SIN_HUELLA","ALERTAS":[3,4,5]})
    raise ValueError(ind)



def test_dashboard_gerencial_con_datos_simulados() -> None:
    """Dibuja el dashboard gerencial con DataFrames falsos (sin Oracle): no debe lanzar excepciones."""
    os.chdir(ROOT)
    orig = (db.DataService.dash, db.DataService.listar, db.DataService.__dict__.get("is_oracle"))
    at = AppTest.from_file(str(ROOT / "streamlit_app.py"), default_timeout=60).run()
    at.button(key="quick_SUPERVISOR_ANH").click().run()
    try:
        db.DataService.dash = lambda self, ind, **k: f(ind, **k)
        db.DataService.is_oracle = property(lambda self: True)
        _listar = orig[1]
        db.DataService.listar = lambda self, c, **k: pd.DataFrame({"ID_TIPO_VEHICULO": [1, 2], "NOMBRE": ["AUTO", "MOTO"]}) if c == "TIPOS_VEHICULO" else _listar(self, c, **k)
        at.switch_page("app_pages/dashboard_gerencial.py").run()
        assert not at.exception, at.exception
        assert len(at.tabs) == 3 and len(at.metric) >= 25
    finally:
        db.DataService.dash, db.DataService.listar = orig[0], orig[1]
        db.DataService.is_oracle = orig[2]


if __name__ == "__main__":
    test_dashboard_gerencial_con_datos_simulados()
    print("Dashboard gerencial: OK")
