"""A small travel booking app. All travelers and bookings are made up."""
import os
from decimal import Decimal, InvalidOperation

import psycopg
from flask import Flask, jsonify, request, send_file

app = Flask(__name__)
READ_ONLY = os.environ.get("READ_ONLY", "false") == "true"
LOCATION = os.environ.get("LOCATION", "unknown")


def connect():
    return psycopg.connect(os.environ["DATABASE_URL"], connect_timeout=5)


@app.get("/health")
def health():
    try:
        with connect() as db:
            db.execute("SELECT 1")
        return jsonify(status="ok")
    except psycopg.Error:
        return jsonify(status="database not reachable"), 503


@app.get("/")
def report():
    with connect() as db:
        count, sales, commission = db.execute(
            "SELECT count(*), coalesce(sum(price), 0), coalesce(sum(commission), 0) FROM bookings"
        ).fetchone()
    return jsonify(running_in=LOCATION, read_only=READ_ONLY, bookings=count,
                   sales=str(sales), commission=str(commission))


@app.get("/app")
def page():
    return send_file("page.html")


@app.get("/tickets")
def tickets():
    with connect() as db:
        rows = db.execute(
            "SELECT id, traveler, destination, price FROM bookings ORDER BY id DESC LIMIT 6"
        ).fetchall()
    return jsonify([dict(id=i, traveler=t, destination=d, price=str(p)) for i, t, d, p in rows])


@app.post("/bookings")
def add_booking():
    if READ_ONLY:
        return jsonify(error="The system is being moved. Please try again soon."), 503
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return jsonify(error="Send JSON."), 400
    traveler, destination = data.get("traveler"), data.get("destination")
    try:
        price = Decimal(str(data.get("price"))).quantize(Decimal("0.01"))
    except InvalidOperation:
        return jsonify(error="price must be a number."), 400
    if not (isinstance(traveler, str) and traveler.strip()
            and isinstance(destination, str) and destination.strip()
            and price.is_finite() and 0 < price < 1_000_000):
        return jsonify(error="Send traveler, destination and a price above 0."), 400
    with connect() as db:
        new_id = db.execute(
            "INSERT INTO bookings (traveler, destination, price, commission) "
            "VALUES (%s, %s, %s, round(%s * 0.12, 2)) RETURNING id",
            (traveler.strip(), destination.strip(), price, price),
        ).fetchone()[0]
    return jsonify(id=new_id), 201
