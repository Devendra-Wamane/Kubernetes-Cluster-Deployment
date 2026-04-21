from flask import Flask, jsonify
import os
import requests
from prometheus_flask_exporter import PrometheusMetrics

app = Flask(__name__)
metrics = PrometheusMetrics(app)
metrics.info('app_info', 'Product service info', version='1.0.0')

products = [
    {"id": 1, "name": "Laptop", "owner_id": 1},
    {"id": 2, "name": "Keyboard", "owner_id": 2},
    {"id": 3, "name": "Mouse", "owner_id": 1},
]

USER_SERVICE_URL = os.getenv("USER_SERVICE_URL", "http://user-service:3001")


@app.route("/health")
def health():
    return jsonify({"status": "ok", "service": "product-service"})


@app.route("/products")
def get_products():
    return jsonify(products)


@app.route("/products/<int:product_id>")
def get_product(product_id: int):
    product = next((p for p in products if p["id"] == product_id), None)
    if not product:
        return jsonify({"error": "Product not found"}), 404

    owner_response = requests.get(f"{USER_SERVICE_URL}/users/{product['owner_id']}", timeout=3)

    if owner_response.status_code == 404:
        product_with_owner = {**product, "owner": None}
        return jsonify(product_with_owner)

    owner_response.raise_for_status()
    owner = owner_response.json()

    product_with_owner = {**product, "owner": owner}
    return jsonify(product_with_owner)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=3002)
