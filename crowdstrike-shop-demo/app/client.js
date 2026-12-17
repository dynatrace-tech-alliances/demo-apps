// Tiny demo storefront client (Node.js port of client.py). Sends about 5 checkouts a second to
// shop-api. Synthetic data only. Built-in modules only.
//
// OneAgent creates a service only for incoming requests, so each checkout is an incoming request to
// this pod's own /checkout endpoint, which then calls shop-api. That gives Dynatrace a shop-client
// service that calls shop-api, and a slow or unavailable shop-api shows up as failed requests here.
const http = require("http");

const PORT = Number(process.env.PORT || 8080);
const URL_API = process.env.SHOP_API_URL || "http://shop-api:8080/checkout";
const TIMEOUT_MS = Number(process.env.CLIENT_TIMEOUT_SECONDS || 2) * 1000;
const PAUSE_MS = Number(process.env.CLIENT_PAUSE_SECONDS || 0.2) * 1000;

const hhmmss = () => new Date().toISOString().slice(11, 19);

// Incoming /checkout: call shop-api and pass a failure on as 5xx, so it counts as a failed request.
async function handleCheckout(res) {
  const customer = `DEMO-${String(Math.floor(Math.random() * 100000)).padStart(5, "0")}`;
  try {
    const r = await fetch(`${URL_API}?customer=${customer}`, { signal: AbortSignal.timeout(TIMEOUT_MS) });
    await r.text();
    res.writeHead(r.status >= 500 ? r.status : 200, { "Content-Type": "text/plain" });
    res.end(String(r.status));
  } catch (err) { // shop-api down, timing out or unreachable
    const name = err.name === "TimeoutError" ? "Timeout" : err.name || "Error";
    res.writeHead(504, { "Content-Type": "text/plain" });
    res.end(`error ${name}`);
  }
}

http.createServer((req, res) => {
  const path = new URL(req.url, "http://localhost").pathname;
  if (req.method === "GET" && path === "/checkout") return handleCheckout(res);
  if (req.method === "GET" && path === "/health") { res.writeHead(200); return res.end("ok"); }
  res.writeHead(404); res.end();
}).listen(PORT, "127.0.0.1", loop);

// Load loop: one checkout at a time against this pod's own endpoint, then a short pause.
async function loop() {
  for (;;) {
    const start = Date.now();
    let result;
    try {
      const r = await fetch(`http://127.0.0.1:${PORT}/checkout`, { signal: AbortSignal.timeout(TIMEOUT_MS + 1000) });
      result = await r.text();
    } catch (err) {
      result = `error ${err.name}`;
    }
    console.log(`${hhmmss()} checkout status/time: ${result} ${((Date.now() - start) / 1000).toFixed(3)}s`);
    await new Promise((r) => setTimeout(r, PAUSE_MS));
  }
}
