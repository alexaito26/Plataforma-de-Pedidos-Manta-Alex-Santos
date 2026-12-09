import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ev = path.join(__dirname, "evidencia");

const read = (name) =>
  fs.readFileSync(path.join(ev, name), "utf8").replace(/^\uFEFF/, "");
const readJson = (name) => JSON.parse(read(name));
const readText = (name) => read(name).replace(/\r\n/g, "\n");

const esc = (value) =>
  String(value)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");

const pretty = (text) => {
  try {
    return JSON.stringify(JSON.parse(text), null, 2);
  } catch {
    return text;
  }
};

const statusClass = (status) => {
  if (status >= 200 && status < 300) return "ok";
  if (status === 409) return "conflict";
  if (status === 422) return "unprocessable";
  if (status >= 500) return "error";
  return "other";
};

const pasos4 = [
  ["4.1", "4.1.json", "lentas=3 · pedido de 5 · clave santos-001"],
  ["4.2", "4.2.json", "sin caos · misma clave · cantidad 7"],
  ["4.3", "4.3.json", "misma clave · cantidad original 5"],
  ["4.4", "4.4.json", "repetición exacta de 4.3"],
  ["4.5", "4.5.json", "misma clave · cantidad 7 (lo decide Pedidos)"],
  ["4.6-a", "4.6-a.json", "lentas=1 · primer envío simultáneo · clave santos-002"],
  ["4.6-b", "4.6-b.json", "lentas=1 · segundo envío simultáneo · clave santos-002"],
];

function tarjetaPaso(titulo, archivo, nota) {
  const p = readJson(archivo);
  const headers = p.headers ?? readText(archivo.replace(".json", "-headers.txt"));
  const body = p.body ?? "";
  const responseBody = p.responseBody ?? "";
  const replay = /Idempotent-Replayed:\s*true/i.test(headers);

  return `
  <section class="card">
    <div class="card-head">
      <div>
        <h3>${esc(titulo)} <span class="muted">${esc(nota)}</span></h3>
        <div class="reqline"><span class="method">${esc(p.metodo)}</span> ${esc(p.url)}</div>
      </div>
      <span class="badge ${statusClass(p.status)}">${p.status}</span>
    </div>
    <div class="grid2">
      <div>
        <h4>Petición</h4>
        <pre class="req">Idempotency-Key: ${esc(p.idempotencyKey)}
Content-Type: application/json

${esc(pretty(body))}</pre>
      </div>
      <div>
        <h4>Respuesta <span class="muted">${p.timeSeconds.toFixed(3)} s</span></h4>
        <pre class="res">${esc(headers.trim())}</pre>
        <pre class="body">${esc(pretty(responseBody))}</pre>
        ${replay ? '<div class="replay">Idempotent-Replayed: true</div>' : ""}
      </div>
    </div>
  </section>`;
}

const cuadre4 = readJson("4.7-cuadre.json");
const cuadre5 = readJson("5.3-cuadre.json");
const logs4Inv = readText("4.8-logs-inventario.txt");
const logs4Ped = readText("4.8-logs-pedidos.txt");
const logs5Inv = readText("5.4-logs-inventario.txt");
const logs5Ped = readText("5.4-logs-pedidos.txt");

const pasos5 = [
  ["5.0", "5.0-normal.json", "pedido normal previo · clave santos-normal"],
  ["5.1", "5.1-pausa.json", "Inventario pausado durante 5 s · clave santos-003"],
  ["5.2", "5.2-replay.json", "reenvío con la misma clave santos-003"],
];

const html = `<!doctype html>
<html lang="es">
<head>
<meta charset="utf-8">
<title>Evidencia Reintentos e Idempotencia</title>
<style>
  @page { size: A4; margin: 16mm 14mm; }
  * { box-sizing: border-box; }
  body { font-family: "Segoe UI", Arial, sans-serif; color: #1f2937; font-size: 11px; line-height: 1.45; margin: 0; }
  h1 { font-size: 26px; margin: 0 0 4px; color: #0f172a; }
  h2 { font-size: 17px; margin: 22px 0 8px; padding-bottom: 4px; border-bottom: 2px solid #e5e7eb; color: #0f172a; }
  h3 { font-size: 13px; margin: 0 0 3px; }
  h4 { font-size: 10px; text-transform: uppercase; letter-spacing: .06em; color: #6b7280; margin: 8px 0 4px; }
  p { margin: 4px 0; }
  .cover { padding: 26px 28px; border-radius: 14px; background: linear-gradient(135deg, #0f172a, #1e3a8a); color: #e5e7eb; margin-bottom: 14px; }
  .cover h1 { color: #fff; }
  .cover a { color: #93c5fd; word-break: break-all; }
  .cover .meta { display: grid; grid-template-columns: 1fr 1fr; gap: 6px 22px; margin-top: 14px; font-size: 11px; }
  .cover .meta b { color: #fff; }
  .muted { color: #6b7280; font-weight: normal; }
  .card { border: 1px solid #e5e7eb; border-radius: 10px; padding: 10px 12px; margin: 10px 0; page-break-inside: avoid; background: #fff; }
  .card-head { display: flex; justify-content: space-between; align-items: flex-start; gap: 12px; }
  .reqline { font-family: Consolas, monospace; font-size: 10px; color: #374151; margin-top: 3px; }
  .method { background: #dbeafe; color: #1d4ed8; font-weight: 700; padding: 1px 5px; border-radius: 4px; }
  .badge { font-weight: 800; font-size: 13px; padding: 4px 9px; border-radius: 6px; color: #fff; }
  .badge.ok { background: #15803d; }
  .badge.conflict { background: #b45309; }
  .badge.unprocessable { background: #b91c1c; }
  .badge.error { background: #7f1d1d; }
  .badge.other { background: #475569; }
  .grid2 { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }
  pre { font-family: Consolas, "Courier New", monospace; font-size: 9px; line-height: 1.35; white-space: pre-wrap; word-break: break-word; background: #f8fafc; border: 1px solid #e2e8f0; border-radius: 6px; padding: 7px; margin: 0 0 5px; }
  pre.res { background: #f1f5f9; }
  pre.body { background: #ecfdf5; border-color: #a7f3d0; }
  .replay { display: inline-block; background: #dcfce7; color: #166534; border: 1px solid #86efac; font-weight: 700; padding: 3px 7px; border-radius: 5px; margin-top: 2px; }
  table { width: 100%; border-collapse: collapse; margin: 6px 0 10px; }
  th, td { border: 1px solid #d1d5db; padding: 5px 7px; text-align: left; }
  th { background: #f3f4f6; }
  td.num { text-align: right; font-variant-numeric: tabular-nums; }
  .logs { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }
  .logs pre { background: #0f172a; color: #d1fae5; border-color: #334155; font-size: 8.4px; max-height: 260px; overflow: hidden; }
  .note { background: #eff6ff; border-left: 4px solid #3b82f6; padding: 7px 10px; border-radius: 4px; margin: 8px 0; }
  .ok-text { color: #15803d; font-weight: 700; }
  .pagebreak { page-break-before: always; }
  ul { margin: 4px 0 6px 18px; padding: 0; }
  li { margin: 2px 0; }
</style>
</head>
<body>

<div class="cover">
  <h1>Reintentos e idempotencia en la Plataforma de Pedidos</h1>
  <p>Evidencia de ejecución con servicios en Docker y pruebas de fallos provocados.</p>
  <div class="meta">
    <div><b>Estudiante:</b> Alex Sebastián Santos Cornejo</div>
    <div><b>Fecha:</b> 09/12/2026</div>
    <div><b>Repositorio:</b> <a href="https://github.com/alexaito26/Plataforma-de-Pedidos-Manta-Alex-Santos">github.com/alexaito26/Plataforma-de-Pedidos-Manta-Alex-Santos</a></div>
    <div><b>Rama:</b> reintentos</div>
  </div>
</div>

<h2>Resumen de la solución</h2>
<ul>
  <li><b>Pedidos</b> lee el encabezado <code>Idempotency-Key</code>; si no viene o está vacío, genera una clave con <code>randomUUID()</code>.</li>
  <li>La clave se envía a <b>Inventario</b> en <code>Reservar</code> y se guarda junto con cada pedido creado.</li>
  <li>Misma clave con el mismo SKU y cantidad: <b>201</b> con el mismo pedido y <code>Idempotent-Replayed: true</code>, sin llamar a Inventario.</li>
  <li>Misma clave con otros datos: <b>422</b>. Inventario responde <code>ALREADY_EXISTS</code> y Pedidos lo traduce a 422.</li>
  <li>Doble clic con la clave aún en proceso: <b>409</b> sin llamar a Inventario.</li>
  <li>Producto de prueba: <b>SANTOS-USB</b> con 25 unidades iniciales. Claves: <code>santos-001</code>, <code>santos-002</code>, <code>santos-003</code>.</li>
</ul>

<h2>4. Pruebas de idempotencia y fallos provocados</h2>
<div class="note">Las tarjetas muestran la petición enviada y la respuesta real obtenida. La colección de Postman incluida en <code>postman/Plataforma-Pedidos.postman_collection.json</code> reproduce esta secuencia.</div>
${pasos4.map(([t, f, n]) => tarjetaPaso(t, f, n)).join("")}

<h2>4.7. Hoja de cuadre</h2>
<table>
  <tr><th>Concepto</th><th>Valor</th></tr>
  <tr><td>Stock inicial de SANTOS-USB</td><td class="num">${cuadre4.stockInicial}</td></tr>
  <tr><td>Stock actual de SANTOS-USB</td><td class="num">${cuadre4.stockActual}</td></tr>
  <tr><td>Unidades en pedidos de SANTOS-USB</td><td class="num">${cuadre4.unidadesEnPedidos}</td></tr>
  <tr><td>Unidades fantasma (reservadas sin pedido)</td><td class="num">${cuadre4.unidadesFantasma}</td></tr>
</table>
<p>Pedidos registrados: ${cuadre4.pedidos.map((p) => `<code>${esc(p.clave)}</code> (${p.cantidad})`).join(", ")}.</p>

<h2>4.8. Terminales de la secuencia</h2>
<div class="logs">
  <div><h4>Inventario</h4><pre>${esc(logs4Inv)}</pre></div>
  <div><h4>Pedidos</h4><pre>${esc(logs4Ped)}</pre></div>
</div>

<div class="pagebreak"></div>
<h2>5. Prueba en contenedores: pausa y recuperación</h2>
<div class="note">
  Se envió primero un pedido normal para que Pedidos ya estuviera conectado a Inventario. Luego se ejecutó
  <code>docker compose pause inventario</code>, se envió un pedido con la clave nueva <code>santos-003</code>,
  se esperaron 5 segundos y se ejecutó <code>docker compose unpause inventario</code>. Finalmente se reenvió
  la misma clave. La petición pausada terminó en <b>${readJson("5.1-pausa.json").status}</b>; el reenvío respondió
  <b>${readJson("5.2-replay.json").status}</b> con <code>Idempotent-Replayed: true</code>.
</div>
${pasos5.map(([t, f, n]) => tarjetaPaso(t, f, n)).join("")}

<h2>5.3. Cuadre final</h2>
<table>
  <tr><th>Concepto</th><th>Valor</th></tr>
  <tr><td>Stock inicial de SANTOS-USB</td><td class="num">${cuadre5.stockInicial}</td></tr>
  <tr><td>Stock final de SANTOS-USB</td><td class="num">${cuadre5.stockActual}</td></tr>
  <tr><td>Unidades en pedidos de SANTOS-USB</td><td class="num">${cuadre5.unidadesEnPedidos}</td></tr>
  <tr><td>Unidades fantasma (reservadas sin pedido)</td><td class="num">${cuadre5.unidadesFantasma}</td></tr>
</table>
<p>Pedidos registrados: ${cuadre5.pedidos.map((p) => `<code>${esc(p.clave)}</code> (${p.cantidad})`).join(", ")}.</p>

<h2>5.4. Terminales de Inventario y Pedidos</h2>
<div class="logs">
  <div><h4>Inventario</h4><pre>${esc(logs5Inv)}</pre></div>
  <div><h4>Pedidos</h4><pre>${esc(logs5Ped)}</pre></div>
</div>

<h2>Cómo reproducir</h2>
<pre>docker compose up -d --build

# 4.1
curl -X POST "http://localhost:3001/caos?lentas=3"
curl -i -X POST "http://localhost:3000/pedidos" \\
  -H "Content-Type: application/json" \\
  -H "Idempotency-Key: santos-001" \\
  -d '{"sku":"SANTOS-USB","cantidad":5}'

# 5. Pausa y recuperación
curl -X POST "http://localhost:3001/caos?lentas=0"
docker compose pause inventario
curl -i -X POST "http://localhost:3000/pedidos" \\
  -H "Content-Type: application/json" \\
  -H "Idempotency-Key: santos-003" \\
  -d '{"sku":"SANTOS-USB","cantidad":2}' &amp;
sleep 5
docker compose unpause inventario</pre>

<p class="muted">Evidencia generada automáticamente a partir de las respuestas HTTP y los logs de Docker Compose. Los datos en memoria se reinician al recrear los contenedores.</p>

</body>
</html>`;

const salidaHtml = path.join(__dirname, "Evidencia-Reintentos.html");
fs.writeFileSync(salidaHtml, html, "utf8");
console.log(salidaHtml);
