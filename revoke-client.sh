#!/bin/bash

# Script to revoke OpenVPN client certificates
#
# Usage: ./revoke-client.sh [-y] CLIENT_NAME
#   -y   skip the confirmation prompt
# For non-interactive use (e.g. the web GUI), export EASYRSA_PASSIN="pass:<CA passphrase>".

ASSUME_YES=0
if [ "$1" = "-y" ] || [ "$1" = "--yes" ]; then
    ASSUME_YES=1
    shift
fi

if [ -z "$1" ]; then
    echo "Usage: ./revoke-client.sh [-y] CLIENT_NAME"
    echo "Example: ./revoke-client.sh john-laptop"
    exit 1
fi

CLIENT_NAME=$1

if [[ ! "$CLIENT_NAME" =~ ^[A-Za-z0-9_-]+$ ]]; then
    echo "Error: invalid CLIENT_NAME."
    exit 1
fi

echo "Revoking client certificate for: $CLIENT_NAME"

# Warn the user
if [ "$ASSUME_YES" -ne 1 ]; then
    read -p "Are you sure you want to revoke $CLIENT_NAME? (y/n) " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        echo "Revocation cancelled."
        exit 1
    fi
fi

# Use a TTY only when run from a terminal; pass the passphrase through when provided
if [ -t 0 ]; then TTY_FLAGS="-it"; else TTY_FLAGS="-i"; fi
if [ -n "$EASYRSA_PASSIN" ]; then export EASYRSA_BATCH=1; fi

# Revoke the certificate
# The 'remove' argument deletes the client's keys/certs from the server's PKI store
if ! docker run -v $PWD/openvpn-data/conf:/etc/openvpn --rm $TTY_FLAGS -e EASYRSA_PASSIN -e EASYRSA_BATCH kylemanna/openvpn ovpn_revokeclient $CLIENT_NAME remove; then
    echo ""
    echo "Error: could not revoke $CLIENT_NAME (wrong CA passphrase, or unknown client)."
    exit 1
fi

# Remove the local config file if it exists
if [ -f "$CLIENT_NAME.ovpn" ]; then
    rm "$CLIENT_NAME.ovpn"
    echo "✓ Local configuration file $CLIENT_NAME.ovpn removed."
fi

echo ""
echo "✓ Client certificate '$CLIENT_NAME' has been revoked."
echo "✓ The client will no longer be able to connect."
echo ""
echo "Note: The server automatically picks up CRL changes, but you can restart "
echo "the container to be absolutely sure: docker-compose restart openvpn"
