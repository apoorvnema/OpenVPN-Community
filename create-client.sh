#!/bin/bash

# Script to create OpenVPN client certificates
#
# Interactive use asks for the CA passphrase. For non-interactive use (e.g. the web GUI),
# export EASYRSA_PASSIN="pass:<CA passphrase>" before running.

if [ -z "$1" ]; then
    echo "Usage: ./create-client.sh CLIENT_NAME"
    echo "Example: ./create-client.sh john-laptop"
    exit 1
fi

CLIENT_NAME=$1

if [[ ! "$CLIENT_NAME" =~ ^[A-Za-z0-9_-]+$ ]]; then
    echo "Error: CLIENT_NAME may only contain letters, numbers, '-' and '_'."
    exit 1
fi

# Use a TTY only when run from a terminal; pass the passphrase through when provided
if [ -t 0 ]; then TTY_FLAGS="-it"; else TTY_FLAGS="-i"; fi
if [ -n "$EASYRSA_PASSIN" ]; then export EASYRSA_BATCH=1; fi

echo "Creating client certificate for: $CLIENT_NAME"

# Generate client certificate without password
if ! docker run -v $PWD/openvpn-data/conf:/etc/openvpn --rm $TTY_FLAGS -e EASYRSA_PASSIN -e EASYRSA_BATCH kylemanna/openvpn easyrsa build-client-full $CLIENT_NAME nopass; then
    echo ""
    echo "Error: could not create the certificate for $CLIENT_NAME (wrong CA passphrase, or the name already exists)."
    exit 1
fi

# Retrieve the client configuration
docker run -v $PWD/openvpn-data/conf:/etc/openvpn --rm kylemanna/openvpn ovpn_getclient $CLIENT_NAME > $CLIENT_NAME.ovpn

echo ""
echo "✓ Client certificate created successfully!"
echo "✓ Configuration file: $CLIENT_NAME.ovpn"
echo ""
echo "Send this .ovpn file to your client and import it into OpenVPN client software."
echo ""
echo "Common OpenVPN clients:"
echo "  - Windows/Mac/Linux: OpenVPN Connect"
echo "  - Android: OpenVPN for Android"
echo "  - iOS: OpenVPN Connect"
