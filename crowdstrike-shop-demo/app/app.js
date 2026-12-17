// Tiny demo checkout API (Node.js port of app.py). Does a fixed amount of CPU work per request so
// that CPU pressure on the pod shows up as slower and failing checkouts. Synthetic data only.
// Built-in modules only: no npm install, so it runs on the public node image with the code from a
// ConfigMap. OneAgent instruments it automatically when the pod is injected.
const http = require("http");
const crypto = require("crypto");

const PORT = Number(process.env.PORT || 8080);
const DEADLINE = Number(process.env.CHECKOUT_DEADLINE_SECONDS || 1.5); // slower than this = failed
const ROUNDS = Number(process.env.WORK_ROUNDS || 30000);               // CPU work per checkout

function send(res, status, body, type = "application/json") {
  res.writeHead(status, { "Content-Type": type });
  res.end(typeof body === "string" ? body : JSON.stringify(body));
}

function checkout(url, res) {
  const start = process.hrtime.bigint();
  const customer = url.searchParams.get("customer") || "DEMO-00001";
  const value = Math.round((20 + Math.random() * 180) * 100) / 100;
  crypto.pbkdf2Sync(customer, "demo", ROUNDS, 32, "sha256");
  const took = Number(process.hrtime.bigint() - start) / 1e9;
  if (took > DEADLINE) {
    console.error(`checkout failed: too slow customer=${customer} value=${value.toFixed(2)} took=${took.toFixed(2)}s`);
    return send(res, 503, { status: "timeout", took: Number(took.toFixed(3)) });
  }
  console.log(`checkout ok customer=${customer} value=${value.toFixed(2)} took=${took.toFixed(3)}s`);
  send(res, 200, { status: "ok", order_value: value, took: Number(took.toFixed(3)) });
}

http.createServer((req, res) => {
  const url = new URL(req.url, "http://localhost");
  if (req.method === "GET" && url.pathname === "/health") return send(res, 200, "ok", "text/plain");
  if (req.method === "GET" && url.pathname === "/checkout") return checkout(url, res);
  send(res, 404, { status: "not found" });
}).listen(PORT, "0.0.0.0", () => console.log(`shop-api listening on ${PORT}`));
