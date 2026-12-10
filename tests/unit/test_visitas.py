"""
Conectados ahora (backend/app/routers/visitas.py): latidos de la tienda y conteo para el panel.
Todo en memoria: sin tocar ninguna base.
"""
import re

import pytest
from pydantic import ValidationError

from backend.app import main
from backend.app.routers import visitas
from backend.app.routers.admin_auth import verificar_admin

CODIGO_A = "0f8e1c2a-3b4d-4e5f-8a9b-0c1d2e3f4a5b"
CODIGO_B = "1a2b3c4d5e6f7a8b9c0d1e2f3a4b5c6d"


class Reloj:
    def __init__(self):
        self.ahora = 1000.0

    def __call__(self):
        return self.ahora


@pytest.fixture(autouse=True)
def memoria_limpia(monkeypatch):
    visitas._conectados.clear()
    reloj = Reloj()
    monkeypatch.setattr(visitas.time, "monotonic", reloj)
    yield reloj
    visitas._conectados.clear()


def latido(codigo, pagina="INICIO", salir=False):
    respuesta = visitas.registrar_latido(visitas.Latido(id=codigo, pagina=pagina, salir=salir))
    assert respuesta.status_code == 204


# ---------- conteo ----------

def test_sin_latidos_no_hay_nadie():
    datos = visitas.conectados_ahora()
    assert datos["conectados"] == 0
    assert datos["por_pagina"] == {p: 0 for p in visitas.PAGINAS}


def test_cuenta_cada_pestana_una_sola_vez_y_por_pagina():
    latido(CODIGO_A, "CATALOGO")
    latido(CODIGO_A, "CATALOGO")
    latido(CODIGO_B, "CARRITO")
    datos = visitas.conectados_ahora()
    assert datos["conectados"] == 2
    assert datos["por_pagina"]["CATALOGO"] == 1 and datos["por_pagina"]["CARRITO"] == 1


def test_el_ultimo_latido_dice_la_pagina_actual():
    latido(CODIGO_A, "INICIO")
    latido(CODIGO_A, "PRODUCTO")
    assert visitas.conectados_ahora()["por_pagina"]["PRODUCTO"] == 1
    assert visitas.conectados_ahora()["por_pagina"]["INICIO"] == 0


def test_salir_lo_quita_enseguida():
    latido(CODIGO_A)
    latido(CODIGO_A, salir=True)
    assert visitas.conectados_ahora()["conectados"] == 0


def test_salir_sin_haber_entrado_no_falla():
    latido(CODIGO_A, salir=True)
    assert visitas.conectados_ahora()["conectados"] == 0


def test_una_pestana_oculta_sigue_contando_hasta_5_minutos_despues_del_ultimo_latido(memoria_limpia):
    latido(CODIGO_A, "PRODUCTO")
    memoria_limpia.ahora += 299                                         # oculta casi 5 minutos: sigue
    datos = visitas.conectados_ahora()
    assert datos["conectados"] == 1 and datos["por_pagina"]["PRODUCTO"] == 1
    memoria_limpia.ahora += 2                                           # pasaron los 5 minutos
    assert visitas.conectados_ahora()["conectados"] == 0
    assert visitas._conectados == {}                                    # los vencidos no quedan en memoria


def test_volver_a_la_vista_renueva_los_5_minutos(memoria_limpia):
    latido(CODIGO_A)
    memoria_limpia.ahora += 200
    latido(CODIGO_A)                                                    # volvio a la pestana
    memoria_limpia.ahora += 200
    assert visitas.conectados_ahora()["conectados"] == 1


def test_la_ventana_es_de_5_minutos():
    assert visitas.VENTANA_SEGUNDOS == 300
    assert visitas.VENTANA_SEGUNDOS > 2 * visitas.INTERVALO_LATIDO_SEGUNDOS   # un latido perdido nunca saca a nadie


def test_el_tope_de_memoria_no_deja_entrar_mas_pero_si_seguir_a_los_que_estan(monkeypatch):
    monkeypatch.setattr(visitas, "MAX_CONECTADOS", 1)
    latido(CODIGO_A, "INICIO")
    latido(CODIGO_B, "INICIO")                       # no entra: memoria llena
    latido(CODIGO_A, "COMBOS")                       # el que ya estaba sigue actualizandose
    datos = visitas.conectados_ahora()
    assert datos["conectados"] == 1 and datos["por_pagina"]["COMBOS"] == 1


# ---------- validacion de lo que manda el navegador ----------

@pytest.mark.parametrize("codigo", ["corto", "x" * 65, "con espacios en el medio!!", "<script>alert(1)</script>", ""])
def test_rechaza_codigos_invalidos(codigo):
    with pytest.raises(ValidationError):
        visitas.Latido(id=codigo, pagina="INICIO")


@pytest.mark.parametrize("pagina", ["ADMIN", "inicio", "", "/admin/usuarios"])
def test_rechaza_paginas_desconocidas(pagina):
    with pytest.raises(ValidationError):
        visitas.Latido(id=CODIGO_A, pagina=pagina)


def test_las_paginas_del_modelo_son_las_que_cuenta_el_panel():
    for pagina in visitas.PAGINAS:
        visitas.Latido(id=CODIGO_A, pagina=pagina)


# ---------- rutas ----------

# Esta version de FastAPI no aplana en main.app.routes las rutas de los routers incluidos: se revisa el router,
# igual que en las demas pruebas, y que main.py lo incluya.
def rutas_del_router():
    return {r.path: r for r in visitas.router.routes}


def test_las_rutas_estan_registradas_y_la_app_las_incluye():
    rutas = rutas_del_router()
    assert "POST" in rutas["/visitas/latido"].methods
    assert "GET" in rutas["/admin/visitas/conectados"].methods
    assert main.visitas_router is visitas.router
    codigo_main = (main.RUTA_PROYECTO / "backend" / "app" / "main.py").read_text(encoding="utf-8")
    assert 'app.include_router(visitas_router, prefix="/api")' in codigo_main


def test_el_conteo_exige_sesion_del_panel_y_el_latido_no():
    rutas = rutas_del_router()
    dependencias = lambda ruta: [d.call for d in rutas[ruta].dependant.dependencies]
    assert verificar_admin in dependencias("/admin/visitas/conectados")
    assert verificar_admin not in dependencias("/visitas/latido")   # la tienda no tiene sesion


# ---------- tienda y panel ----------

def leer(*partes):
    return main.RUTA_FRONTEND.joinpath(*partes).read_text(encoding="utf-8")


def test_la_tienda_late_solo_con_la_pestana_a_la_vista():
    codigo = leer("js", "main.js")
    assert 'const URL_LATIDO = "/api/visitas/latido";' in codigo
    assert re.search(r"const LATIDO_MS = (\d+);", codigo).group(1) == str(visitas.INTERVALO_LATIDO_SEGUNDOS * 1000)
    assert 'document.visibilityState === "visible"' in codigo
    assert 'addEventListener("visibilitychange", actualizarLatido)' in codigo
    # el "me voy" se manda solo al cerrar o irse del sitio (pagehide), no al ocultar la pestana
    assert codigo.count("enviarLatido(true)") == 1
    assert codigo.index('addEventListener("pagehide"') < codigo.index("enviarLatido(true)")
    assert 'addEventListener("pagehide"' in codigo and "sendBeacon" in codigo
    assert "sessionStorage" in codigo and "document.cookie" not in codigo


def test_la_tienda_carga_la_version_nueva_de_main_js():
    assert "/frontend/js/main.js?v=20261210b" in leer("index.html")


def test_la_pantalla_del_panel_lee_el_conteo_sin_innerhtml():
    codigo = leer("js", "admin-visitas.js")
    assert 'const URL_CONECTADOS = "/api/admin/visitas/conectados";' in codigo
    assert "fetchAdmin(" in codigo and "innerHTML" not in codigo
    for pagina in visitas.PAGINAS:
        assert f"{pagina}:" in codigo, pagina
    html = leer("admin-visitas.html")
    assert html.index("admin-sesion.js") < html.index("admin-visitas.js")
