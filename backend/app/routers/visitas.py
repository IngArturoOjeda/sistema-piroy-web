"""Conectados ahora: cuantas personas estuvieron activas en la tienda en los ultimos 5 minutos, y en que pagina.

Cada pestana de la tienda que esta A LA VISTA manda un "latido" cada 30 segundos con un codigo al azar (generado
en el navegador, distinto en cada pestana; no es una cookie ni identifica a nadie) y la pagina que muestra. Si se
oculta (otra pestana, otra app) deja de latir y sigue contando hasta VENTANA_SEGUNDOS despues de su ultimo latido;
si se cierra o se va del sitio avisa que se va y deja de contar enseguida.

Todo vive en la memoria del servidor (sin tablas): se pierde al reiniciar o desplegar, lo que no importa para un
numero "ahora". Supone un solo proceso de uvicorn (render.yaml no usa --workers); con varios, cada uno contaria
solo a los suyos. No se guarda IP ni ningun dato del visitante.
"""
import threading
import time
from typing import Literal

from fastapi import APIRouter, Depends, Response, status
from pydantic import BaseModel, Field

from backend.app.routers.admin_auth import verificar_admin

router = APIRouter(tags=["Visitas"])

INTERVALO_LATIDO_SEGUNDOS = 30  # debe coincidir con LATIDO_MS de frontend/js/main.js
VENTANA_SEGUNDOS = 300          # "activos en los ultimos 5 minutos" (una pestana oculta un rato sigue contando)
MAX_CONECTADOS = 5000           # tope de memoria: alguien mandando codigos inventados no puede llenarla

PAGINAS = ("INICIO", "CATALOGO", "PROMOCIONES", "COMBOS", "PRODUCTO", "CARRITO")


class Latido(BaseModel):
    id: str = Field(pattern=r"^[A-Za-z0-9-]{16,64}$")
    pagina: Literal["INICIO", "CATALOGO", "PROMOCIONES", "COMBOS", "PRODUCTO", "CARRITO"]
    salir: bool = False


# codigo de la pestana -> (momento del ultimo latido, pagina)
_conectados: dict[str, tuple[float, str]] = {}
_candado = threading.Lock()  # las rutas sincronas corren en varios hilos a la vez


def _quitar_vencidos(ahora: float) -> None:
    limite = ahora - VENTANA_SEGUNDOS
    for codigo in [c for c, (momento, _) in _conectados.items() if momento < limite]:
        del _conectados[codigo]


@router.post("/visitas/latido", status_code=status.HTTP_204_NO_CONTENT)
def registrar_latido(datos: Latido):
    ahora = time.monotonic()
    with _candado:
        if datos.salir:
            _conectados.pop(datos.id, None)
        else:
            _quitar_vencidos(ahora)
            if datos.id in _conectados or len(_conectados) < MAX_CONECTADOS:
                _conectados[datos.id] = (ahora, datos.pagina)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.get("/admin/visitas/conectados", dependencies=[Depends(verificar_admin)])
def conectados_ahora():
    with _candado:
        _quitar_vencidos(time.monotonic())
        paginas = [pagina for _, pagina in _conectados.values()]
    return {
        "conectados": len(paginas),
        "por_pagina": {pagina: paginas.count(pagina) for pagina in PAGINAS},
        "ventana_segundos": VENTANA_SEGUNDOS,
    }
