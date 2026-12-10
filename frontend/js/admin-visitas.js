// Pantalla "Conectados ahora" del panel: cuántas personas tienen la tienda abierta y a la vista, y en qué página.
// Lee GET /api/admin/visitas/conectados (el servidor cuenta los avisos que manda la tienda; ver main.js).
// Se actualiza sola cada 15 s, solo mientras esta pantalla está a la vista.

const URL_CONECTADOS = "/api/admin/visitas/conectados";
const ACTUALIZAR_CADA_MS = 15000;

const NOMBRES_PAGINA = {
    INICIO: "Portada",
    CATALOGO: "Catálogo",
    PROMOCIONES: "Promociones",
    COMBOS: "Combos",
    PRODUCTO: "Página de un producto",
    CARRITO: "Carrito abierto",
};

const cantidadUI = document.getElementById("visitas-cantidad");
const textoUI = document.getElementById("visitas-texto");
const actualizadoUI = document.getElementById("visitas-actualizado");
const paginasUI = document.getElementById("visitas-paginas");
const btnRecargarUI = document.getElementById("btn-recargar-visitas");

let temporizadorVisitas = null;

function dibujarPaginas(porPagina) {
    paginasUI.replaceChildren();
    Object.entries(NOMBRES_PAGINA).forEach(([clave, nombre]) => {
        const fila = document.createElement("tr");
        const celdaNombre = document.createElement("td");
        const celdaCantidad = document.createElement("td");
        celdaNombre.textContent = nombre;
        celdaCantidad.textContent = String(porPagina[clave] || 0);
        fila.append(celdaNombre, celdaCantidad);
        paginasUI.appendChild(fila);
    });
}

async function cargarConectados() {
    btnRecargarUI.disabled = true;
    try {
        const respuesta = await fetchAdmin(URL_CONECTADOS);
        if (!respuesta.ok) throw new Error(`HTTP ${respuesta.status}`);
        const datos = await respuesta.json();
        cantidadUI.textContent = String(datos.conectados);
        textoUI.textContent = datos.conectados === 1 ? "persona conectada" : "personas conectadas";
        dibujarPaginas(datos.por_pagina || {});
        actualizadoUI.textContent = `Actualizado a las ${new Date().toLocaleTimeString("es-PY")}`;
    } catch (error) {
        actualizadoUI.textContent = "No se pudo leer el número de conectados. Se reintenta solo en unos segundos.";
    } finally {
        btnRecargarUI.disabled = false;
    }
}

// Solo consulta mientras la pantalla está a la vista: con la pestaña oculta no gasta pedidos al servidor
function actualizarSondeo() {
    clearInterval(temporizadorVisitas);
    temporizadorVisitas = null;
    if (document.visibilityState === "visible") {
        cargarConectados();
        temporizadorVisitas = setInterval(cargarConectados, ACTUALIZAR_CADA_MS);
    }
}

btnRecargarUI.addEventListener("click", cargarConectados);
document.addEventListener("visibilitychange", actualizarSondeo);
dibujarPaginas({});
promesaSesionAdmin.then(actualizarSondeo);
