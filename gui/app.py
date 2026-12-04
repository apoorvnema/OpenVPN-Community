"""Web GUI for the OpenVPN-Community / Wireguard-Community scripts.

Every action runs the same shell scripts as the command line (create-client.sh,
revoke-client.sh, list-clients.sh, show-client.sh), so the GUI and the CLI always
see and change the same clients.
"""

import io
import json
import os
import re
import secrets
import subprocess
import sys
import threading
import time
from datetime import timedelta

import segno
from flask import Flask, Response, abort, jsonify, request, send_from_directory, session
from werkzeug.security import check_password_hash, generate_password_hash

VPN_TYPE = os.environ.get("VPN_TYPE", "wireguard")
REPO_DIR = os.environ.get("REPO_DIR", "/repo")
DATA_DIR = os.environ.get("DATA_DIR", "/data")
PASSWORD_FILE = os.path.join(DATA_DIR, "password.hash")
SECRET_FILE = os.path.join(DATA_DIR, "secret.key")

IS_OPENVPN = VPN_TYPE == "openvpn"
CONF_EXT = ".ovpn" if IS_OPENVPN else ".conf"
NAME_RE = re.compile(r"^[A-Za-z0-9_-]{1,64}$")
ANSI_RE = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")
CSRF_HEADER = "X-VPN-GUI"

MAX_FAILURES = 5
LOCKOUT_SECONDS = 300

write_lock = threading.Lock()  # one create/revoke at a time
failures = {}  # ip -> (count, first_failure_time)
failures_lock = threading.Lock()


def load_secret_key():
    os.makedirs(DATA_DIR, exist_ok=True)
    if not os.path.exists(SECRET_FILE):
        old_umask = os.umask(0o077)
        try:
            with open(SECRET_FILE, "w") as f:
                f.write(secrets.token_hex(32))
        finally:
            os.umask(old_umask)
    with open(SECRET_FILE) as f:
        return f.read().strip()


app = Flask(__name__, static_folder="static", static_url_path="/static")
app.config.update(
    SECRET_KEY=load_secret_key(),
    SESSION_COOKIE_NAME="vpn_gui_session",
    SESSION_COOKIE_SECURE=True,
    SESSION_COOKIE_HTTPONLY=True,
    SESSION_COOKIE_SAMESITE="Strict",
    PERMANENT_SESSION_LIFETIME=timedelta(hours=12),
    MAX_CONTENT_LENGTH=16 * 1024,
)


# ---------------------------------------------------------------- helpers

def run_script(script, *args, passphrase=None, timeout=180):
    """Run one of the repository's scripts exactly as the CLI would."""
    env = dict(os.environ)
    env.pop("EASYRSA_PASSIN", None)
    if passphrase:
        env["EASYRSA_PASSIN"] = "pass:" + passphrase
    try:
        proc = subprocess.run(
            ["bash", os.path.join(REPO_DIR, script), *args],
            cwd=REPO_DIR,
            env=env,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return 124, "Timed out while running " + script
    output = ANSI_RE.sub("", proc.stdout + proc.stderr)
    return proc.returncode, output


def clean_output(text):
    """Drop terminal QR codes and blank noise from script output shown in the GUI."""
    lines = [l for l in text.splitlines() if not re.search("[▀-▟]", l)]
    return "\n".join(lines).strip()


def valid_name(name):
    if not isinstance(name, str) or not NAME_RE.match(name):
        abort(400, description="Client name may only contain letters, numbers, '-' and '_' (max 64).")
    return name


def remove_local_copy(name):
    # The CLI leaves NAME.conf/.ovpn in the repo folder for you to copy; the GUI offers
    # a download instead, so it does not leave private keys lying around.
    path = os.path.join(REPO_DIR, name + CONF_EXT)
    if os.path.isfile(path):
        os.remove(path)


def client_ip():
    return request.remote_addr or "unknown"


# ---------------------------------------------------------------- security

@app.before_request
def protect_api():
    if not request.path.startswith("/api/") or request.path == "/api/session":
        return None
    # A custom header can't be sent cross-site without CORS, which blocks CSRF
    if request.headers.get(CSRF_HEADER) != "1":
        abort(403, description="Missing request header.")
    if request.path != "/api/login" and not session.get("auth"):
        abort(401, description="Please log in.")
    return None


@app.after_request
def security_headers(resp):
    resp.headers["Content-Security-Policy"] = (
        "default-src 'self'; img-src 'self' blob: data:; style-src 'self'; script-src 'self'; "
        "frame-ancestors 'none'; base-uri 'none'; form-action 'self'"
    )
    resp.headers["X-Frame-Options"] = "DENY"
    resp.headers["X-Content-Type-Options"] = "nosniff"
    resp.headers["Referrer-Policy"] = "no-referrer"
    resp.headers["Strict-Transport-Security"] = "max-age=31536000"
    if request.path.startswith("/api/"):
        resp.headers["Cache-Control"] = "no-store"
    return resp


@app.errorhandler(400)
@app.errorhandler(401)
@app.errorhandler(403)
@app.errorhandler(404)
@app.errorhandler(429)
def json_error(err):
    return jsonify(ok=False, error=getattr(err, "description", str(err))), err.code


# ---------------------------------------------------------------- pages

@app.get("/")
def index():
    return send_from_directory(app.static_folder, "index.html")


# ---------------------------------------------------------------- auth

@app.get("/api/session")
def get_session():
    return jsonify(logged_in=bool(session.get("auth")), vpn_type=VPN_TYPE,
                   needs_passphrase=IS_OPENVPN, conf_ext=CONF_EXT)


@app.post("/api/login")
def login():
    ip = client_ip()
    now = time.time()
    with failures_lock:
        count, first = failures.get(ip, (0, now))
        if now - first > LOCKOUT_SECONDS:
            count, first = 0, now
        if count >= MAX_FAILURES:
            abort(429, description="Too many failed logins. Try again in a few minutes.")

    password = (request.get_json(silent=True) or {}).get("password", "")
    try:
        with open(PASSWORD_FILE) as f:
            stored = f.read().strip()
    except OSError:
        abort(403, description="No admin password set. Run ./setup-gui.sh on the server.")

    if isinstance(password, str) and password and check_password_hash(stored, password):
        with failures_lock:
            failures.pop(ip, None)
        session.clear()
        session.permanent = True
        session["auth"] = True
        return jsonify(ok=True)

    with failures_lock:
        failures[ip] = (count + 1, first)
    time.sleep(1)
    abort(401, description="Wrong password.")


@app.post("/api/logout")
def logout():
    session.clear()
    return jsonify(ok=True)


# ---------------------------------------------------------------- clients

@app.get("/api/clients")
def list_clients():
    code, out = run_script("list-clients.sh", "--json", timeout=60)
    try:
        data = json.loads(out.strip().splitlines()[-1])
    except (ValueError, IndexError):
        data = {"error": out.strip() or "list-clients.sh failed"}
    if code != 0 or "error" in data:
        return jsonify(ok=False, error=data.get("error", "list-clients.sh failed")), 502
    data["clients"].sort(key=lambda c: (c["status"] != "ACTIVE", c["name"].lower()))
    return jsonify(ok=True, **data)


@app.post("/api/clients")
def create_client():
    body = request.get_json(silent=True) or {}
    name = valid_name(body.get("name"))
    passphrase = body.get("passphrase") or None
    if IS_OPENVPN and not passphrase:
        abort(400, description="The CA passphrase is required.")
    with write_lock:
        code, out = run_script("create-client.sh", name, passphrase=passphrase)
        if code == 0:
            remove_local_copy(name)
    return jsonify(ok=code == 0, output=clean_output(out)), (200 if code == 0 else 400)


@app.delete("/api/clients/<name>")
def revoke_client(name):
    valid_name(name)
    body = request.get_json(silent=True) or {}
    passphrase = body.get("passphrase") or None
    if IS_OPENVPN and not passphrase:
        abort(400, description="The CA passphrase is required.")
    with write_lock:
        code, out = run_script("revoke-client.sh", "-y", name, passphrase=passphrase)
    return jsonify(ok=code == 0, output=clean_output(out)), (200 if code == 0 else 400)


def get_config(name):
    code, out = run_script("show-client.sh", name, "--stdout", timeout=60)
    if code != 0:
        abort(404, description=out.strip() or "Client not found.")
    return out


@app.get("/api/clients/<name>/config")
def download_config(name):
    valid_name(name)
    return Response(get_config(name), mimetype="application/octet-stream",
                    headers={"Content-Disposition": f'attachment; filename="{name}{CONF_EXT}"'})


@app.get("/api/clients/<name>/qr")
def qr_code(name):
    valid_name(name)
    if IS_OPENVPN:
        abort(404, description="OpenVPN profiles are too large for a QR code; download the file instead.")
    buf = io.BytesIO()
    segno.make(get_config(name), error="l", micro=False).save(buf, kind="svg", scale=8, border=2)
    return Response(buf.getvalue(), mimetype="image/svg+xml")


# ---------------------------------------------------------------- CLI

if __name__ == "__main__" and len(sys.argv) > 1 and sys.argv[1] == "hash-password":
    pw = sys.stdin.read().rstrip("\n")
    if len(pw) < 8:
        print("Password must be at least 8 characters.", file=sys.stderr)
        sys.exit(1)
    os.makedirs(DATA_DIR, exist_ok=True)
    old_umask = os.umask(0o077)
    with open(PASSWORD_FILE, "w") as f:
        f.write(generate_password_hash(pw))
    os.umask(old_umask)
    print("Admin password saved.")
