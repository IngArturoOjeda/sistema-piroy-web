// ----------------------------------------------------
// ASISTENTE VIRTUAL (chat flotante)
// ----------------------------------------------------
// Botón en la esquina inferior derecha que abre una ventana de chat. Cada mensaje va a POST /api/chat con el
// historial de la conversación; el servidor consulta el catálogo (PostgreSQL) y responde con Claude.
// El historial vive en sessionStorage: sobrevive a la navegación entre productos y se borra al cerrar la pestaña.
// Todo texto se pinta con textContent (nunca innerHTML): los enlaces se arman como nodos.
function montarChat() {
    "use strict";

    const CLAVE_HISTORIAL = "agrovetzo_chat";
    const CLAVE_ABIERTO = "agrovetzo_chat_abierto";
    const MAX_GUARDADOS = 30;          // mensajes que se conservan en la pestaña
    const MAX_ENVIADOS = 10;           // mensajes previos que se mandan al servidor (el servidor también recorta)
    const MAX_LARGO = 500;             // debe coincidir con MAX_LARGO_MENSAJE de backend/app/routers/chat.py
    const MAX_LARGO_HISTORIAL = 2000;  // MAX_LARGO_HISTORIAL del servidor
    const SALUDO = "¡Hola! Soy el asistente virtual de AGRO-VETZO. Preguntame por productos, precios, " +
        "disponibilidad, envíos o formas de pago.";
    const ERROR_RED = "No pude conectarme. Revisá tu conexión y probá de nuevo.";

    let historial = leerHistorial();
    let esperando = false;

    // ---------- almacenamiento ----------

    function leerHistorial() {
        try {
            const datos = JSON.parse(sessionStorage.getItem(CLAVE_HISTORIAL) || "[]");
            if (!Array.isArray(datos)) return [];
            return datos.filter(m => m && (m.role === "user" || m.role === "assistant") &&
                typeof m.content === "string" && m.content.trim() !== "");
        } catch (e) {
            return []; // navegación privada sin sessionStorage o dato roto: se empieza de cero
        }
    }

    function guardarHistorial() {
        historial = historial.slice(-MAX_GUARDADOS);
        try {
            sessionStorage.setItem(CLAVE_HISTORIAL, JSON.stringify(historial));
        } catch (e) { /* sin sessionStorage la conversación dura lo que la página */ }
    }

    function guardarAbierto(abierto) {
        try {
            sessionStorage.setItem(CLAVE_ABIERTO, abierto ? "1" : "0");
        } catch (e) { /* nada */ }
    }

    // ---------- interfaz ----------

    const boton = document.createElement("button");
    boton.type = "button";
    boton.className = "chat-boton";
    boton.setAttribute("aria-label", "Abrir el chat de ayuda");
    boton.setAttribute("aria-expanded", "false");
    boton.setAttribute("aria-controls", "chat-ventana");
    boton.innerHTML =
        '<svg class="chat-icono-abrir" viewBox="0 0 24 24" width="28" height="28" aria-hidden="true">' +
        '<path fill="currentColor" d="M4 3h16a2 2 0 0 1 2 2v11a2 2 0 0 1-2 2H8l-4 4V5a2 2 0 0 1 2-2zm3 6v2h2V9H7zm4 ' +
        '0v2h2V9h-2zm4 0v2h2V9h-2z"/></svg>' +
        '<svg class="chat-icono-cerrar" viewBox="0 0 24 24" width="26" height="26" aria-hidden="true">' +
        '<path d="M6 6l12 12M18 6 6 18" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"/></svg>';

    const ventana = document.createElement("section");
    ventana.id = "chat-ventana";
    ventana.className = "chat-ventana";
    ventana.hidden = true;
    ventana.setAttribute("aria-label", "Chat con el asistente virtual");

    const cabecera = document.createElement("header");
    cabecera.className = "chat-cabecera";
    const titulo = document.createElement("div");
    titulo.className = "chat-titulo";
    const nombre = document.createElement("strong");
    nombre.textContent = "Asistente AGRO-VETZO";
    const subtitulo = document.createElement("span");
    subtitulo.textContent = "Respuestas automáticas";
    titulo.append(nombre, subtitulo);
    const btnNueva = document.createElement("button");
    btnNueva.type = "button";
    btnNueva.className = "chat-nueva";
    btnNueva.textContent = "Nueva";
    btnNueva.title = "Empezar una conversación nueva";
    const btnCerrar = document.createElement("button");
    btnCerrar.type = "button";
    btnCerrar.className = "chat-cerrar";
    btnCerrar.setAttribute("aria-label", "Cerrar el chat");
    btnCerrar.textContent = "×";
    cabecera.append(titulo, btnNueva, btnCerrar);

    const lista = document.createElement("div");
    lista.className = "chat-mensajes";
    lista.setAttribute("role", "log");
    lista.setAttribute("aria-live", "polite");

    const escribiendo = document.createElement("div");
    escribiendo.className = "chat-mensaje chat-asistente chat-escribiendo";
    escribiendo.hidden = true;
    escribiendo.setAttribute("aria-label", "El asistente está escribiendo");
    const textoEscribiendo = document.createElement("span");
    textoEscribiendo.textContent = "Escribiendo";
    const puntos = document.createElement("span");
    puntos.className = "chat-puntos";
    puntos.setAttribute("aria-hidden", "true");
    puntos.append(document.createElement("i"), document.createElement("i"), document.createElement("i"));
    escribiendo.append(textoEscribiendo, puntos);

    const formulario = document.createElement("form");
    formulario.className = "chat-formulario";
    const campo = document.createElement("textarea");
    campo.className = "chat-campo";
    campo.rows = 1;
    campo.maxLength = MAX_LARGO;
    campo.placeholder = "Escribí tu consulta...";
    campo.setAttribute("aria-label", "Tu mensaje");
    const btnEnviar = document.createElement("button");
    btnEnviar.type = "submit";
    btnEnviar.className = "chat-enviar";
    btnEnviar.setAttribute("aria-label", "Enviar");
    btnEnviar.innerHTML = '<svg viewBox="0 0 24 24" width="22" height="22" aria-hidden="true">' +
        '<path fill="currentColor" d="M2 21 23 12 2 3v7l15 2-15 2z"/></svg>';
    formulario.append(campo, btnEnviar);

    const pie = document.createElement("p");
    pie.className = "chat-pie";
    pie.textContent = "No compartas datos personales ni de tarjetas en este chat.";

    ventana.append(cabecera, lista, formulario, pie);
    document.body.append(ventana, boton);

    // Solo dos clases de enlace: productos de la tienda (/producto/123) y el WhatsApp de la tienda. Llegan como
    // [texto](enlace) (el texto queda como botón) o sueltos; cualquier otro enlace se muestra como texto plano.
    const PATRON_ENLACE_CON_TEXTO = /\[([^\]\n]{1,100})\]\(([^)\s]*)\)/g;
    // Enlaces sueltos solo como palabra completa: no dentro de otra dirección (evil.com/producto/1) ni con letras
    // pegadas (/producto/123abc)
    const PATRON_ENLACE_SUELTO = /(?<![\w\/.:-])((?:https?:\/\/)?(?:www\.)?wa\.me\/[^\s<>"')]*|\/producto\/\d+(?![\w\/-]))/g;
    const ES_PRODUCTO = /^\/producto\/\d+$/;
    const ES_WHATSAPP = /^(?:https?:\/\/)?(?:www\.)?wa\.me\//;

    function crearEnlace(url, etiqueta) {
        const enlace = document.createElement("a");
        if (ES_PRODUCTO.test(url)) {
            enlace.href = url;
            enlace.textContent = etiqueta || "Ver producto";
            enlace.addEventListener("click", evento => {
                // Navegación interna: sin recargar, para que el carrito (en memoria) no se pierda
                if (evento.button !== 0 || evento.ctrlKey || evento.metaKey || evento.shiftKey || evento.altKey) return;
                if (typeof irA !== "function") return;
                evento.preventDefault();
                irA(url);
                if (window.matchMedia("(max-width: 600px)").matches) cerrar();
            });
            return enlace;
        }
        if (ES_WHATSAPP.test(url)) {
            // Siempre el número de la tienda (WHATSAPP_NUMERO de main.js), sin mensaje prellenado
            const numero = typeof WHATSAPP_NUMERO === "string" ? WHATSAPP_NUMERO : "595981492482";
            enlace.href = `https://wa.me/${numero}`;
            enlace.target = "_blank";
            enlace.rel = "noopener";
            enlace.textContent = etiqueta || "WhatsApp";
            return enlace;
        }
        return null;
    }

    function pintarEnlacesSueltos(elemento, texto) {
        let ultimo = 0;
        for (const coincidencia of texto.matchAll(PATRON_ENLACE_SUELTO)) {
            const url = coincidencia[0].replace(/[.,;:!?]+$/, ""); // el punto final de la oración no es del enlace
            const inicio = coincidencia.index;
            if (inicio > ultimo) elemento.append(texto.slice(ultimo, inicio));
            elemento.append(crearEnlace(url) || url);
            ultimo = inicio + url.length;
        }
        if (ultimo < texto.length) elemento.append(texto.slice(ultimo));
    }

    function pintarTexto(elemento, texto) {
        let ultimo = 0;
        for (const coincidencia of texto.matchAll(PATRON_ENLACE_CON_TEXTO)) {
            const [completo, etiqueta, url] = coincidencia;
            if (coincidencia.index > ultimo) pintarEnlacesSueltos(elemento, texto.slice(ultimo, coincidencia.index));
            elemento.append(crearEnlace(url, etiqueta) || etiqueta); // enlace no permitido: queda solo el texto
            ultimo = coincidencia.index + completo.length;
        }
        if (ultimo < texto.length) pintarEnlacesSueltos(elemento, texto.slice(ultimo));
    }

    // Por si el modelo usa **negrita** igual: se muestra en negrita (como nodo, nunca con innerHTML)
    function pintarConNegritas(elemento, texto) {
        const partes = texto.split(/\*\*(.+?)\*\*/g); // impares = lo que iba entre ** **
        partes.forEach((parte, i) => {
            if (!parte) return;
            if (i % 2 === 1) {
                const fuerte = document.createElement("strong");
                pintarTexto(fuerte, parte);
                elemento.append(fuerte);
            } else {
                pintarTexto(elemento, parte);
            }
        });
    }

    function agregarBurbuja(rol, texto, { error = false } = {}) {
        const burbuja = document.createElement("div");
        burbuja.className = "chat-mensaje " + (rol === "user" ? "chat-cliente" : "chat-asistente");
        if (error) burbuja.classList.add("chat-error");
        if (rol === "user") burbuja.textContent = texto;   // lo del cliente se muestra tal cual lo escribió
        else pintarConNegritas(burbuja, texto);
        lista.insertBefore(burbuja, escribiendo);
        lista.scrollTop = lista.scrollHeight;
    }

    function pintarConversacion() {
        lista.replaceChildren(escribiendo);
        agregarBurbuja("assistant", SALUDO);
        historial.forEach(m => agregarBurbuja(m.role, m.content));
    }

    function abrir() {
        ventana.hidden = false;
        boton.classList.add("abierto");
        boton.setAttribute("aria-expanded", "true");
        boton.setAttribute("aria-label", "Cerrar el chat de ayuda");
        guardarAbierto(true);
        lista.scrollTop = lista.scrollHeight;
        campo.focus();
    }

    function cerrar() {
        ventana.hidden = true;
        boton.classList.remove("abierto");
        boton.setAttribute("aria-expanded", "false");
        boton.setAttribute("aria-label", "Abrir el chat de ayuda");
        guardarAbierto(false);
    }

    function ponerEsperando(valor) {
        esperando = valor;
        escribiendo.hidden = !valor;
        btnEnviar.disabled = valor;
        if (valor) lista.scrollTop = lista.scrollHeight;
    }

    // ---------- envío ----------

    async function enviar(texto) {
        const previos = historial.slice(-MAX_ENVIADOS).map(m => ({
            role: m.role,
            content: m.content.slice(0, MAX_LARGO_HISTORIAL),
        }));
        historial.push({ role: "user", content: texto });
        guardarHistorial();
        agregarBurbuja("user", texto);
        ponerEsperando(true);

        try {
            const respuesta = await fetch("/api/chat", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({ mensaje: texto, historial: previos }),
            });
            const datos = await respuesta.json().catch(() => ({}));
            if (respuesta.ok && typeof datos.respuesta === "string") {
                historial.push({ role: "assistant", content: datos.respuesta });
                guardarHistorial();
                agregarBurbuja("assistant", datos.respuesta);
            } else {
                // Error: se muestra pero no se guarda (no forma parte de la conversación que ve el asistente)
                const mensaje = typeof datos.detail === "string" ? datos.detail : ERROR_RED;
                agregarBurbuja("assistant", mensaje, { error: true });
            }
        } catch (e) {
            agregarBurbuja("assistant", ERROR_RED, { error: true });
        } finally {
            ponerEsperando(false);
        }
    }

    formulario.addEventListener("submit", evento => {
        evento.preventDefault();
        const texto = campo.value.trim();
        if (!texto || esperando) return;
        campo.value = "";
        ajustarAltura();
        enviar(texto.slice(0, MAX_LARGO));
    });

    // Enter envía; Mayús+Enter hace un salto de línea
    campo.addEventListener("keydown", evento => {
        if (evento.key === "Enter" && !evento.shiftKey && !evento.isComposing) {
            evento.preventDefault();
            formulario.requestSubmit();
        }
    });

    function ajustarAltura() {
        campo.style.height = "auto";
        campo.style.height = Math.min(campo.scrollHeight, 110) + "px";
    }
    campo.addEventListener("input", ajustarAltura);

    boton.addEventListener("click", () => (ventana.hidden ? abrir() : cerrar()));
    btnCerrar.addEventListener("click", cerrar);
    btnNueva.addEventListener("click", () => {
        if (esperando) return;
        historial = [];
        guardarHistorial();
        pintarConversacion();
        campo.focus();
    });
    ventana.addEventListener("keydown", evento => {
        if (evento.key === "Escape") {
            cerrar();
            boton.focus();
        }
    });

    pintarConversacion();
    let estabaAbierto = false;
    try {
        estabaAbierto = sessionStorage.getItem(CLAVE_ABIERTO) === "1";
    } catch (e) { /* nada */ }
    // En el celular la ventana ocupa casi toda la pantalla: al recargar no se reabre sola
    if (estabaAbierto && !window.matchMedia("(max-width: 600px)").matches) abrir();
}

// El chat se muestra solo si el servidor lo tiene habilitado (HABILITAR_CHAT=1). Si no responde, no aparece.
fetch("/api/chat/estado")
    .then(respuesta => (respuesta.ok ? respuesta.json() : {}))
    .then(datos => { if (datos.habilitado === true) montarChat(); })
    .catch(() => { /* sin conexión: sin chat */ });
