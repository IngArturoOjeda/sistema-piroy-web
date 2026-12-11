# AGENTS.md

## Propósito

Reglas de trabajo para cualquier agente de IA que modifique este repositorio.

Antes de escribir código, leer también:
- `ARCHITECTURE.md`
- `ROADMAP.md`

## Forma de trabajo

1. Trabajar paso a paso.
2. No implementar varias etapas grandes al mismo tiempo.
3. Antes de cambiar código, explicar brevemente qué se va a modificar.
4. No inventar nombres de tablas, columnas o endpoints no confirmados.
5. Si falta información del sistema VFP o SQL Server, pedirla primero.
6. Mantener compatibilidad con Visual FoxPro 9 + SQL Server.
7. No reescribir el sistema local.
8. No exponer SQL Server directamente a Internet.
9. No abrir públicamente el puerto 1433.
10. No hacer que una venta local dependa de Internet.
11. No ejecutar llamadas HTTP desde triggers SQL Server.
12. Usar variables de entorno para credenciales y secretos.
13. Nunca subir credenciales reales a Git.
14. Implementar y probar una etapa antes de continuar.
15. Priorizar simplicidad, seguridad, idempotencia y recuperación ante fallos.
16. Si un cambio hace que algo documentado en `AGENTS.md`, `ARCHITECTURE.md`, `ROADMAP.md` o cualquier otro `.md` del proyecto deje de ser cierto (un endpoint que migra de base, una fase que se completa, una regla que cambia), actualizar ese documento en el mismo cambio. No dejarlo para una revisión aparte: un `.md` desactualizado es peor que no tenerlo, porque el próximo agente (de IA o humano) confía en él.

## Stack

### Sistema local
- Visual FoxPro 9.0
- SQL Server
- Dos equipos en red local
- Un equipo actúa como SQL Server + punto de venta
- El segundo equipo es punto de venta conectado por LAN

### E-commerce
- Python
- FastAPI
- Uvicorn
- HTML
- CSS
- JavaScript
- PostgreSQL
- Render como plataforma cloud prevista para producción

## Responsabilidades

### SQL Server
Fuente principal de:
- stock real
- artículos operativos
- tipos de artículos
- precios base
- activo/inactivo
- ventas locales
- pedidos web ya recibidos por el negocio

### PostgreSQL
Base utilizada por el e-commerce:
- artículos destinados a web
- categorías/tipos necesarios
- stock web
- datos comerciales web
- promociones web
- pedidos generados por clientes
- publicación web

### Sincronizador Python
Puente entre SQL Server local y FastAPI/PostgreSQL en Render.

Debe:
- leer cambios pendientes de SQL Server;
- enviarlos por HTTPS a FastAPI;
- descargar pedidos pendientes;
- insertarlos en SQL Server;
- manejar reintentos sin perder información.

## Regla final de acceso a bases

El backend nació consultando SQL Server desde localhost. Esa migración
**ya está completa**: ningún router del backend consulta SQL Server.

La arquitectura objetivo, ya alcanzada, es:

```text
backend/app -> PostgreSQL
sincronizador/ -> SQL Server
```

Vale para `categories.py`, `items.py`, `sync.py`, `admin.py` y `banners.py`. El viejo
`promos.py` (que consultaba SQL Server) y `backend/app/database.py` (pyodbc) se retiraron:
las promociones ahora viven en la tabla `promocion` de PostgreSQL.

Los endpoints públicos del ecommerce NO deben consultar SQL Server.

## Código actual confirmado

Actualmente existen:
- `backend/app/database_postgres.py` -> PostgreSQL con psycopg (usado por todos los routers)
- `backend/app/routers/categories.py`
- `backend/app/routers/items.py` (catálogo, combos, promociones, detalle de producto, pedidos)
- `backend/app/routers/sync.py`
- `backend/app/routers/admin.py`
- `backend/app/routers/banners.py`
- `backend/app/routers/visitas.py` (conectados ahora; cuenta en memoria, sin base de datos)
- `backend/app/routers/chat.py` (asistente virtual: Claude + búsqueda de solo lectura en PostgreSQL)
- `backend/app/schemas.py`
- `frontend/js/main.js`

Todos los routers consultan PostgreSQL (salvo `visitas.py`, que no usa base; `chat.py` además llama a la API de Anthropic con `ANTHROPIC_API_KEY`); SQL Server solo lo usa el sincronizador
(`sincronizador/database.py`). Detalle completo en `ARCHITECTURE.md`, sección
"Backend actual vs arquitectura objetivo".

## Reglas para pedidos

El frontend actual envía:
- id/art_cod
- nombre
- precio
- cantidad

Regla de seguridad:
- confiar en `id/art_cod` y `cantidad` después de validarlos;
- NO confiar en `nombre` ni `precio` enviados por el navegador;
- FastAPI debe consultar PostgreSQL y obtener allí nombre/precio oficiales. El precio oficial es el
  de la promoción vigente (tabla `promocion`) si la hay, o el de lista;
- el `precio` del navegador solo se **compara** con el oficial: si difiere (una promoción empezó o
  terminó), el servidor responde 409 y no guarda nada; nunca se usa para cobrar.

## Artículos web

SQL Server debe tener un indicador equivalente a:

```text
llevar_web
```

- `0`: no participa del ecommerce.
- `1`: puede sincronizarse a PostgreSQL.

Todo artículo nuevo debería comenzar con `llevar_web = 0`.

PostgreSQL debe tener un campo distinto:

```text
mostrar_web
```

Este controla si el artículo ya sincronizado se muestra públicamente.

## Render

Render se usa para:
- FastAPI/Uvicorn y la aplicación web: ya desplegados con `render.yaml`
  (servicio `agrovetzo-web`, `https://agrovetzo-web.onrender.com`, plan free,
  despliegue automático en cada push a `main`);
- PostgreSQL administrado.

Los secretos del servicio se cargan a mano en el panel de Render (`sync: false`
en `render.yaml`). El backend publicado usa `requirements-render.txt` (sin
`pyodbc`): el backend publicado no consulta SQL Server.
Como cada push a `main` despliega, correr `tests/unit` antes de subir.

El sincronizador NO se ejecutará en Render. Correrá dentro de la agroveterinaria y se comunicará hacia Render mediante HTTPS.

## Seguridad de secretos

Nunca copiar secretos reales a:
- archivos Markdown;
- `.env.example`;
- Git;
- logs;
- mensajes públicos.

`.env.example` debe contener solo valores ficticios.

## Estado actual

Funcionando en producción (detalle por fase en `ROADMAP.md`):
- tienda y panel en Render, con `www.agrovetzo.com.py`;
- sincronizador en el servidor del negocio, cada 5 minutos: artículos, kits, stock, tipos y unidades hacia la web
  (tablas `CAMBIOS_*`, pendientes con `version_actual > version_enviada`) y pedidos web hacia SQL Server.

En curso: visor VFP de pedidos web (Fase 12; falta instalarlo en el servidor del negocio) y asistente virtual del chat (Fase 21; oculto en producción con `HABILITAR_CHAT` hasta terminar el desarrollo).
Diferido: sincronizar promociones (Fase 19, etapa 5).

Antes de continuar con cambios grandes, revisar `ARCHITECTURE.md` y `ROADMAP.md`.
