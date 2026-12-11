"""Tiny demo storefront client. Sends about 5 checkouts a second to shop-api. Each checkout is
recorded as a request of this service, so a slow or unavailable shop-api shows up as failed
requests here. Synthetic data only."""
import logging
import os
import random
import time

import requests
from opentelemetry import trace
from opentelemetry.trace import SpanKind, Status, StatusCode

logging.basicConfig(level=logging.INFO, format="%(message)s")
log = logging.getLogger("shop-client")
tracer = trace.get_tracer("shop-client")

URL = os.getenv("SHOP_API_URL", "http://shop-api:8080/checkout")
TIMEOUT = float(os.getenv("CLIENT_TIMEOUT_SECONDS", "2"))
PAUSE = float(os.getenv("CLIENT_PAUSE_SECONDS", "0.2"))


def checkout_once():
    customer = f"DEMO-{random.randint(0, 99999):05d}"
    start = time.time()
    with tracer.start_as_current_span("checkout", kind=SpanKind.SERVER) as span:
        span.set_attribute("shop.customer", customer)
        try:
            resp = requests.get(URL, params={"customer": customer}, timeout=TIMEOUT)
            span.set_attribute("http.response.status_code", resp.status_code)
            if resp.status_code >= 500:
                span.set_status(Status(StatusCode.ERROR, f"shop-api returned {resp.status_code}"))
            result = str(resp.status_code)
        except requests.RequestException as exc:  # shop-api down, timing out or unreachable
            span.record_exception(exc)
            span.set_status(Status(StatusCode.ERROR, type(exc).__name__))
            result = f"error {type(exc).__name__}"
    log.info("%s checkout status/time: %s %.3fs", time.strftime("%H:%M:%S", time.gmtime()), result, time.time() - start)


if __name__ == "__main__":
    while True:
        checkout_once()
        time.sleep(PAUSE)
