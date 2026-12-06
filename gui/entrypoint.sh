#!/bin/sh
set -e
mkdir -p /data

if [ "$1" = "hash-password" ]; then
    exec python /app/app.py hash-password
fi

if [ ! -f /data/password.hash ]; then
    echo "No admin password set. Run ./setup-gui.sh on the server." >&2
    exit 1
fi

# Self-signed certificate on first start (replace gui-data/tls.crt and tls.key with your own if you have one)
if [ ! -f /data/tls.crt ] || [ ! -f /data/tls.key ]; then
    echo "Generating self-signed HTTPS certificate..."
    openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=vpn-gui" \
        -keyout /data/tls.key -out /data/tls.crt 2>/dev/null
    chmod 600 /data/tls.key
fi

cd /app
exec gunicorn --workers 1 --threads 8 --timeout 300 --bind 0.0.0.0:8443 \
    --certfile /data/tls.crt --keyfile /data/tls.key \
    --access-logfile - app:app
