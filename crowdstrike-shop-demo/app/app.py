"""Tiny demo checkout API. Does a fixed amount of CPU work per request so that CPU
pressure on the pod shows up as slower and failing checkouts. Synthetic data only."""
import hashlib
import logging
import os
import random
import time

from flask import Flask, jsonify, request

logging.basicConfig(level=logging.INFO, format="%(message)s")
log = logging.getLogger("shop-api")
app = Flask(__name__)

DEADLINE = float(os.getenv("CHECKOUT_DEADLINE_SECONDS", "1.5"))  # slower than this = failed
ROUNDS = int(os.getenv("WORK_ROUNDS", "30000"))                  # CPU work per checkout


@app.get("/health")
def health():
    return "ok"


@app.get("/checkout")
def checkout():
    start = time.time()
    customer = request.args.get("customer", "DEMO-00001")
    value = round(random.uniform(20, 200), 2)
    hashlib.pbkdf2_hmac("sha256", customer.encode(), b"demo", ROUNDS)
    took = time.time() - start
    if took > DEADLINE:
        log.error("checkout failed: too slow customer=%s value=%.2f took=%.2fs", customer, value, took)
        return jsonify(status="timeout", took=round(took, 3)), 503
    log.info("checkout ok customer=%s value=%.2f took=%.3fs", customer, value, took)
    return jsonify(status="ok", order_value=value, took=round(took, 3))


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8080, threaded=True)
