#!/bin/bash

# Web GUI Setup Script
# Builds and starts the web GUI for managing OpenVPN clients.
#
# Usage: ./setup-gui.sh              first-time setup (or re-run to change access mode/port)
#        ./setup-gui.sh --password   change the admin password
#
# Optional environment override:
#   GUI_PORT   port the GUI listens on (default: the value saved in .env, else 8443)

set -e

PROJECT="openvpn-gui"
COMPOSE_FILE="docker-compose.gui.yaml"
VPN_CHECK="openvpn-data/conf/openvpn.conf"
VPN_SETUP_SCRIPT="setup-openvpn.sh"
CONTAINER_NAME="openvpn-gui"
DEFAULT_GUI_PORT=8443

# Port: GUI_PORT environment variable > value already saved in .env > default
if [ -z "$GUI_PORT" ] && [ -f .env ]; then
    GUI_PORT=$(grep -E '^GUI_PORT=' .env | tail -n 1 | cut -d= -f2)
fi
GUI_PORT="${GUI_PORT:-$DEFAULT_GUI_PORT}"

echo "=== VPN Web GUI Setup Script ==="

# Use "docker compose" (v2) if available, otherwise fall back to "docker-compose"
if docker compose version >/dev/null 2>&1; then
    COMPOSE="docker compose"
elif command -v docker-compose >/dev/null 2>&1; then
    COMPOSE="docker-compose"
else
    echo "Error: Docker Compose is not installed."
    exit 1
fi
COMPOSE="$COMPOSE -p $PROJECT -f $COMPOSE_FILE"

if [ ! -f "$VPN_CHECK" ]; then
    echo "Error: the VPN server is not set up yet. Run ./$VPN_SETUP_SCRIPT first."
    exit 1
fi

# Set KEY=VALUE in .env, replacing any previous value
set_env() {
    touch .env
    grep -v "^$1=" .env > .env.tmp || true
    echo "$1=$2" >> .env.tmp
    mv .env.tmp .env
}

ask_password() {
    while true; do
        read -s -p "Choose an admin password for the GUI (min. 8 characters): " PW1; echo
        read -s -p "Repeat the password: " PW2; echo
        if [ "$PW1" != "$PW2" ]; then
            echo "Passwords do not match, try again."
        elif [ ${#PW1} -lt 8 ]; then
            echo "Password is too short, try again."
        else
            break
        fi
    done
    printf '%s' "$PW1" | $COMPOSE run --rm -T --no-deps vpn-gui hash-password
    unset PW1 PW2
}

mkdir -p gui-data

if [ "$1" = "--password" ]; then
    ask_password
    echo "✓ Password changed. Sign in again with the new password."
    exit 0
fi

# Step 1: Choose how the GUI is reachable
echo ""
echo "Step 1: How should the GUI be reachable?"
echo "1) Private - only through an SSH tunnel (recommended)"
echo "2) Public  - on the server's public IP (restrict the port in your firewall!)"
read -p "Enter choice (1-2) [1]: " access

case ${access:-1} in
    1) GUI_BIND="127.0.0.1" ;;
    2) GUI_BIND="0.0.0.0" ;;
    *)
        echo "Invalid choice. Exiting."
        exit 1
        ;;
esac

# Make sure the port is free (or already used by this GUI)
PORT_OWNER=$(docker ps --filter "publish=$GUI_PORT" --format '{{.Names}}' | grep -vx "$CONTAINER_NAME" | head -n 1 || true)
if [ -z "$PORT_OWNER" ] \
    && ! docker ps --filter "publish=$GUI_PORT" --format '{{.Names}}' | grep -qx "$CONTAINER_NAME" \
    && (exec 3<>"/dev/tcp/127.0.0.1/$GUI_PORT") 2>/dev/null; then
    PORT_OWNER="another program"
fi
if [ -n "$PORT_OWNER" ]; then
    echo ""
    echo "Error: port $GUI_PORT is already in use by $PORT_OWNER."
    echo "Choose another port, for example:"
    echo "  GUI_PORT=$((GUI_PORT + 2)) ./setup-gui.sh"
    exit 1
fi

set_env HOST_DIR "$PWD"
set_env GUI_BIND "$GUI_BIND"
set_env GUI_PORT "$GUI_PORT"

# Step 2: Build the GUI image
echo ""
echo "Step 2: Building the GUI image..."
$COMPOSE build

# Step 3: Admin password
if [ ! -f gui-data/password.hash ]; then
    echo ""
    echo "Step 3: Setting the admin password..."
    ask_password
else
    echo ""
    echo "Step 3: Keeping the existing admin password (change it with ./setup-gui.sh --password)."
fi

# Step 4: Start the GUI
echo ""
echo "Step 4: Starting the GUI..."
$COMPOSE up -d

PUBLIC_IP=$(curl -s --max-time 5 http://checkip.amazonaws.com || true)
PUBLIC_IP=${PUBLIC_IP:-YOUR_SERVER_IP}

echo ""
echo "=== VPN Web GUI is Running! ==="
echo ""
if [ "$GUI_BIND" = "127.0.0.1" ]; then
    echo "The GUI only listens on this server. From your own computer, open an SSH tunnel:"
    echo "  ssh -L $GUI_PORT:localhost:$GUI_PORT <user>@$PUBLIC_IP"
    echo "then browse to:"
    echo "  https://localhost:$GUI_PORT"
else
    echo "Browse to:"
    echo "  https://$PUBLIC_IP:$GUI_PORT"
    echo ""
    echo "Open port $GUI_PORT/tcp in your firewall / security group ONLY for your own IP address!"
fi
echo ""
echo "The certificate is self-signed, so your browser will show a warning the first time."
echo "You can keep using the command-line scripts as well - both manage the same clients."
