# Docker OpenVPN Server Setup

This repository contains scripts to easily set up an OpenVPN server using Docker containers. It supports multiple cloud providers and simplifies client certificate management.
   - The script will create a file named `client-name.ovpn`
   - Transfer this file securely to your client device

## Directory Structure After Setup

After running the setup script, your directory structure will look like this:
```
.
├── README.md
├── create-client.sh
├── docker-compose.gui.yaml
├── docker-compose.yaml
├── gui/                  # web GUI (optional)
├── gui-data/             # GUI password hash and HTTPS certificate (created by setup-gui.sh)
├── list-clients.sh
├── openvpn-data/
│   └── conf/
│       ├── ccd/
│       ├── crl.pem
│       ├── openvpn.conf
│       ├── ovpn_env.sh
│       ├── pki/
│       └── server.conf
├── revoke-client.sh
├── setup-gui.sh
├── setup-openvpn.sh
└── show-client.sh
```

Key files:
- `server.conf`: Contains the server configuration including routing rules
- `openvpn.conf`: Main OpenVPN configuration file
- `pki/`: Contains all certificates and keys
- `ccd/`: Client-specific configurations directory

## Client Setup scripts to easily set up an OpenVPN server using Docker containers. It supports multiple cloud providers and makes it simple to manage client certificates.

## Prerequisites

- Docker and Docker Compose installed on your server
- A cloud VM/instance with ports opened:
  - UDP 1194 (OpenVPN)
- Bash shell environment

## Supported Cloud Providers

- Amazon Web Services (AWS)
- Google Cloud Platform (GCP)
- Microsoft Azure
- Oracle Cloud Infrastructure (OCI)
- DigitalOcean
- And others (manual IP input available)

## Quick Start

1. Clone this repository to your server:
   ```bash
   git clone https://github.com/apoorvnema/OpenVPN-Community.git
   cd OpenVPN-Community
   ```

2. Make the scripts executable:
   ```bash
   chmod +x *.sh
   ```

3. Run the setup script:
   ```bash
   ./setup-openvpn.sh
   ```
   - Choose your cloud provider when prompted
   - Set a passphrase for the PKI when asked (remember this!)

4. Configure traffic routing:
   ```bash
   echo 'push "redirect-gateway def1"' > openvpn-data/conf/server.conf
   ```
   This configuration ensures that all client traffic is routed through the VPN.

5. Create a client certificate:
   ```bash
   ./create-client.sh client-name
   ```
   Replace `client-name` with your desired client identifier (e.g., laptop, phone, etc.)

5. Find your client configuration:
   - The script will create a file named `client-name.ovpn`
   - Transfer this file securely to your client device

## Client Setup

1. Install an OpenVPN client on your device:
   - **Windows/Mac/Linux**: [OpenVPN Connect](https://openvpn.net/client/)
   - **Android**: [OpenVPN for Android](https://play.google.com/store/apps/details?id=de.blinkt.openvpn)
   - **iOS**: [OpenVPN Connect](https://apps.apple.com/app/openvpn-connect/id590379981)

2. Import the `.ovpn` file into your OpenVPN client

3. Connect to your VPN server

## Management

- To create additional client certificates:
  ```bash
  ./create-client.sh another-client
  ```

- To revoke a client certificate (asks for confirmation and the PKI passphrase, then deletes the local `.ovpn` file):
  ```bash
  ./revoke-client.sh client-name
  ```
  The server picks up the updated CRL automatically for new connections; a client that is connected at that moment stays connected until it reconnects, so restart the server to cut it off immediately: `docker-compose restart openvpn`. Use `-y` to skip the confirmation prompt.

- To list all clients with their status (ACTIVE/OFFLINE), last login, session duration and real IP:
  ```bash
  ./list-clients.sh
  ```
  Requires the `openvpn` container to be running. Works with the default awk on Ubuntu/Debian (mawk 1.3.4+) or GNU awk. The status is refreshed by OpenVPN every 60 seconds, and `--json` prints machine-readable output.

- To export an existing client's `.ovpn` file again (no passphrase needed):
  ```bash
  ./show-client.sh client-name
  ```

- For scripting, `create-client.sh` and `revoke-client.sh` can run without prompts by passing the CA passphrase in the environment:
  ```bash
  EASYRSA_PASSIN="pass:your-ca-passphrase" ./revoke-client.sh -y client-name
  ```

- Each client gets their own `.ovpn` file
- Keep these files secure as they contain the certificates needed to connect to your VPN

## Web GUI (optional)

Manage clients from your browser instead of (or as well as) the command line. The GUI runs the very same scripts, so both always show the same clients: a client created in the GUI appears in `./list-clients.sh`, and one revoked from the CLI disappears from the GUI.

What it does:
- Sign in with an admin password
- Client list with Active/Offline status, last login, session duration and real IP (refreshes every 10 seconds), plus search
- Add a client and download its `.ovpn` file
- Download the `.ovpn` file of any existing client
- Revoke a client
- Works on phones, light and dark mode

Creating and revoking ask for the CA passphrase each time; it is passed to the script once and never stored.

### Set up the GUI

Run this after `./setup-openvpn.sh`:
```bash
./setup-gui.sh
```
- Choose **Private** (recommended): the GUI only listens on the server itself, and you reach it through an SSH tunnel:
  ```bash
  ssh -L 8443:localhost:8443 user@your-server-ip
  ```
  then open **https**://localhost:8443 (with `https`: plain `http` gives an empty page)
- Or choose **Public**: open https://your-server-ip:8443, and allow TCP 8443 in your firewall / security group **only from your own IP address**
- Pick an admin password when asked

The GUI uses a self-signed HTTPS certificate, so your browser warns about it the first time. To use your own certificate, replace `gui-data/tls.crt` and `gui-data/tls.key`, then restart the GUI.

### Manage the GUI

```bash
./setup-gui.sh --password                                            # change the admin password
./setup-gui.sh                                                       # change access mode/port, or rebuild after git pull
docker compose -p openvpn-gui -f docker-compose.gui.yaml logs -f     # GUI logs
docker compose -p openvpn-gui -f docker-compose.gui.yaml down        # stop the GUI (the VPN keeps running)
```
The GUI uses port 8443 (the Wireguard-Community GUI uses 8444, so both can run on one server). To use another port, run `GUI_PORT=9443 ./setup-gui.sh` once; the port is saved in `.env` and kept on later runs.

### GUI security

- The GUI container controls Docker on the server (it needs this to run the scripts), which is equivalent to root access. Anyone who can sign in can create and revoke VPN clients, so use a strong password and prefer Private mode.
- After 5 wrong passwords from the same address, sign-in is blocked for 5 minutes.
- Sessions expire after 12 hours.

## Security Notes

- Store the PKI passphrase safely
- Keep `.ovpn` files secure
- Each client should have their own certificate
- Revoke certificates of lost devices or departed users with `./revoke-client.sh`

## License

This project uses the [kylemanna/openvpn](https://github.com/kylemanna/docker-openvpn) Docker image which is licensed under the GNU General Public License v2.0 (GPL-2.0). As such, this project is also distributed under the terms of GNU General Public License v2.0.

The setup and configuration scripts in this repository that wrap the Docker image are also licensed under GPL-2.0 to maintain license compatibility.

## Contributing

Feel free to open issues or submit pull requests for improvements.
