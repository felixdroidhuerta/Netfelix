const invoke = window.__TAURI__?.core?.invoke;
const $ = (id) => document.getElementById(id);
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
let status;
let step = 0;
let dir = '';
let desktop = true;
let installing = false;

const messages = [
  '¡Hola! Soy Netsy. Vamos a dejar Netfelix listo para que organices tus listas.',
  'Elige dónde quieres instalarlo. Yo me encargo del resto.',
  'Revisa tus opciones y empezamos cuando quieras.',
  'Estoy preparando Netfelix. Ya casi podemos explorar.',
  '¡Listo! Netfelix ya te espera. Nos vemos dentro.'
];

function render(stepNumber, title, lead, body, buttons) {
  step = stepNumber;
  document.querySelector('.netsy-stage').dataset.pose = stepNumber===4?'jump':stepNumber===3 && !title.includes('detenido')?'run':'wave';
  $('step-label').textContent = `PASO ${String(Math.min(stepNumber + 1, 4)).padStart(2, '0')} / 04`;
  $('progress-bars').innerHTML = [0,1,2,3].map((n) => `<i class="${n < stepNumber ? 'past' : n === stepNumber ? 'now' : ''}"></i>`).join('');
  $('speech').textContent = messages[stepNumber];
  $('speech').classList.remove('pulse'); void $('speech').offsetWidth; $('speech').classList.add('pulse');
  $('screen').innerHTML = `<span class="eyebrow">NETFELIX · INSTALACIÓN</span><h1>${title}</h1><p class="lead">${lead}</p>${body}`;
  $('actions').innerHTML = buttons;
  $('screen').focus();
}

function welcome() {
  render(0, 'Tu mundo de listas,<br><strong>en un solo lugar.</strong>', 'Instala Netfelix para añadir, sincronizar y explorar listas M3U y W3U desde tu equipo.',
    `<div class="mini-list"><div class="mini-row"><span class="dot">↻</span>Sincroniza tus listas cuando quieras</div><div class="mini-row"><span class="dot">▶</span>Busca y reproduce desde una sola ventana</div><div class="mini-row"><span class="dot">★</span>Netsy te acompaña durante la instalación</div></div>`,
    `<button class="btn plain" id="quit">Salir</button><span class="spacer"></span><button class="btn primary" id="next">Empezar →</button>`);
  $('quit').onclick = () => invoke('close_window');
  $('next').onclick = folder;
}

function folder() {
  render(1, 'Hazlo <strong>tuyo.</strong>', 'Elige la carpeta de instalación y si quieres un acceso directo en el escritorio.',
    `<label class="field-label" for="path">CARPETA DE INSTALACIÓN</label><div class="field-row"><input id="path" class="path-field" spellcheck="false" value="${esc(dir)}"><button class="btn" id="browse">Elegir…</button></div><p class="hint">Se instala solo para tu usuario. No necesita permisos de administrador.</p><label class="toggle"><input id="desktop" type="checkbox" ${desktop ? 'checked' : ''}>Crear acceso directo en el escritorio</label>`,
    `<button class="btn" id="back">Atrás</button><span class="spacer"></span><button class="btn primary" id="next">Continuar →</button>`);
  $('path').oninput = (e) => { dir = e.target.value; };
  $('desktop').onchange = (e) => { desktop = e.target.checked; };
  $('browse').onclick = async () => { const selected = await invoke('pick_folder'); if (selected) { dir = selected; folder(); } };
  $('back').onclick = welcome;
  $('next').onclick = () => { if (!dir.trim()) { $('path').focus(); return; } ready(); };
}

function ready() {
  render(2, 'Todo <strong>preparado.</strong>', 'Estos son los ajustes que usaré para instalar Netfelix.',
    `<div class="summary"><div class="summary-row"><span>Aplicación</span><b>Netfelix ${esc(status.version)}</b></div><div class="summary-row"><span>Ubicación</span><b title="${esc(dir)}">${esc(dir)}</b></div><div class="summary-row"><span>Acceso en escritorio</span><b>${desktop ? 'Sí' : 'No'}</b></div></div><p class="notice">Tus listas y preferencias guardadas se conservan al actualizar Netfelix.</p>`,
    `<button class="btn" id="back">Atrás</button><span class="spacer"></span><button class="btn primary" id="install">Instalar Netfelix →</button>`);
  $('back').onclick = folder;
  $('install').onclick = install;
}

async function install() {
  if (installing) return;
  installing = true;
  render(3, 'Netfelix está <strong>en camino.</strong>', 'Estoy copiando la aplicación y preparando sus accesos.',
    `<div class="install-status"><div class="install-line"><span class="spinner"></span>Instalando los archivos de Netfelix…</div><div class="install-line"><span class="check">✓</span> Tus listas y preferencias no se modifican</div></div>`,
    `<span class="spacer"></span><button class="btn primary" disabled>Instalando…</button>`);
  try {
    await invoke('install_app', { directory: dir, desktop });
    done();
  } catch (error) {
    installing = false;
    render(3, 'Algo nos ha <strong>detenido.</strong>', 'La instalación no terminó. Puedes volver a intentarlo.',
      `<div class="error">${esc(error)}</div>`,
      `<button class="btn" id="back">Cambiar carpeta</button><span class="spacer"></span><button class="btn primary" id="retry">Reintentar</button>`);
    $('back').onclick = folder;
    $('retry').onclick = install;
  }
}

function done() {
  render(4, 'Ya está <strong>listo.</strong>', 'Netfelix está instalado. Ábrelo para sincronizar tus listas y empezar a explorar.',
    `<div class="mini-list"><div class="mini-row"><span class="dot">✓</span>Aplicación instalada</div><div class="mini-row"><span class="dot">✓</span>Preparada para M3U y W3U</div></div>`,
    `<button class="btn plain" id="finish">Cerrar</button><span class="spacer"></span><button class="btn primary" id="open">Abrir Netfelix →</button>`);
  $('finish').onclick = () => invoke('close_window');
  $('open').onclick = async () => { await invoke('open_app', { directory: dir }); await invoke('close_window'); };
}

$('minimize').onclick = () => invoke('minimize_window');
$('close').onclick = () => { if (!installing) invoke('close_window'); };

try {
  status = await invoke('status');
  dir = status.directory;
  welcome();
} catch (error) {
  $('screen').innerHTML = `<h1>No se pudo abrir el instalador</h1><p class="error">${esc(error)}</p>`;
}
