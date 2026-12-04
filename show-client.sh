#!/bin/bash

# Script to re-export an existing OpenVPN client's configuration
#
# Usage: ./show-client.sh CLIENT_NAME [--stdout]
#   --stdout   print the configuration instead of writing CLIENT_NAME.ovpn

if [ -z "$1" ]; then
    echo "Usage: ./show-client.sh CLIENT_NAME [--stdout]"
    echo "Example: ./show-client.sh john-laptop"
    exit 1
fi

CLIENT_NAME=$1

if [[ ! "$CLIENT_NAME" =~ ^[A-Za-z0-9_-]+$ ]]; then
    echo "Error: invalid CLIENT_NAME." >&2
    exit 1
fi

CONFIG=$(docker run -v $PWD/openvpn-data/conf:/etc/openvpn --rm kylemanna/openvpn ovpn_getclient $CLIENT_NAME 2>/dev/null)

if ! echo "$CONFIG" | grep -q "BEGIN CERTIFICATE"; then
    echo "Error: no certificate found for '$CLIENT_NAME'. Run ./list-clients.sh to see all clients." >&2
    exit 1
fi

if [ "$2" = "--stdout" ]; then
    echo "$CONFIG"
    exit 0
fi

(umask 077; echo "$CONFIG" > "$CLIENT_NAME.ovpn")
echo "✓ Configuration file written to: $CLIENT_NAME.ovpn"
