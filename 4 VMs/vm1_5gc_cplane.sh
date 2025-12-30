#!/bin/bash
#
# VM1: Open5GS 5GC C-Plane Setup Script
# 
# This script:
# - Installs MongoDB, Open5GS, and WebUI
# - Patches existing config files
#

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Source configuration
if [ -f "$SCRIPT_DIR/config.env" ]; then
    source "$SCRIPT_DIR/config.env"
elif [ -f "$HOME/config.env" ]; then
    source "$HOME/config.env"
else
    echo "ERROR: config.env not found!"
    echo "Please place config.env in the same directory as this script or in \$HOME"
    exit 1
fi

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log_info() { echo -e "${GREEN}[INFO]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

log_info "Starting Open5GS 5GC C-Plane installation..."
log_info "Using configuration:"
log_info "  C-Plane IP: $VM1_IP"
log_info "  U-Plane IP: $VM2_IP"
log_info "  PLMN: $PLMN (MCC: $MCC, MNC: $MNC)"

# ============================================
# 1. MongoDB Installation
# ============================================
log_info "Installing MongoDB..."

sudo apt update
sudo apt install -y gnupg curl

curl -fsSL https://pgp.mongodb.com/server-8.0.asc | sudo gpg -o /usr/share/keyrings/mongodb-server-8.0.gpg --dearmor --yes

echo "deb [ arch=amd64,arm64 signed-by=/usr/share/keyrings/mongodb-server-8.0.gpg] https://repo.mongodb.org/apt/ubuntu jammy/mongodb-org/8.0 multiverse" | sudo tee /etc/apt/sources.list.d/mongodb-org-8.0.list

sudo apt update
sudo apt install -y mongodb-org
sudo systemctl start mongod
sudo systemctl enable mongod

log_info "MongoDB installed and started."

# ============================================
# 2. Open5GS Build Dependencies Installation
# ============================================
log_info "Installing build dependencies..."

sudo apt install -y \
    python3-pip python3-setuptools python3-wheel \
    ninja-build build-essential flex bison git cmake \
    libsctp-dev libgnutls28-dev libgcrypt-dev libssl-dev \
    libmongoc-dev libbson-dev libyaml-dev libnghttp2-dev \
    libmicrohttpd-dev libcurl4-gnutls-dev libtins-dev \
    libtalloc-dev meson

if apt-cache show libidn-dev > /dev/null 2>&1; then
    sudo apt-get install -y --no-install-recommends libidn-dev
else
    sudo apt-get install -y --no-install-recommends libidn11-dev
fi

log_info "Build dependencies installed."

# ============================================
# 3. Clone and Build Open5GS
# ============================================
log_info "Cloning and building Open5GS..."

cd $HOME
if [ -d "open5gs" ]; then
    log_warn "Open5GS directory already exists. Skipping clone..."
else
    git clone https://github.com/open5gs/open5gs
fi

cd open5gs
git checkout $OPEN5GS_VERSION

meson build --prefix=$(pwd)/install
ninja -C build
ninja -C build install

log_info "Open5GS built successfully."

# Create log directory
sudo mkdir -p /var/log/open5gs
sudo chmod 777 /var/log/open5gs

# ============================================
# 4. Patch Open5GS Configuration Files
# ============================================
log_info "Patching Open5GS configuration files..."

CONFIG_DIR="$HOME/open5gs/install/etc/open5gs"

# Patch amf.yaml
log_info "Patching amf.yaml..."

# Change ngap server address
sed -i '/^  ngap:/,/^  metrics:/ s/address: 127\.0\.0\.5/address: '"$VM1_IP"'/' $CONFIG_DIR/amf.yaml

# Change guami section mcc/mnc
sed -i '/^  guami:/,/^  tai:/ s/mcc: 999/mcc: '"$MCC"'/' $CONFIG_DIR/amf.yaml
sed -i '/^  guami:/,/^  tai:/ s/mnc: 70/mnc: '"$MNC"'/' $CONFIG_DIR/amf.yaml

# Change tai section mcc/mnc
sed -i '/^  tai:/,/^  plmn_support:/ s/mcc: 999/mcc: '"$MCC"'/' $CONFIG_DIR/amf.yaml
sed -i '/^  tai:/,/^  plmn_support:/ s/mnc: 70/mnc: '"$MNC"'/' $CONFIG_DIR/amf.yaml

# Change plmn_support section mcc/mnc
sed -i '/^  plmn_support:/,/^  security:/ s/mcc: 999/mcc: '"$MCC"'/' $CONFIG_DIR/amf.yaml
sed -i '/^  plmn_support:/,/^  security:/ s/mnc: 70/mnc: '"$MNC"'/' $CONFIG_DIR/amf.yaml

# Add sd after "sst: 1" in plmn_support section
if ! grep -A1 "plmn_support:" $CONFIG_DIR/amf.yaml | grep -q "sd:"; then
    sed -i '/^  plmn_support:/,/^  security:/ {
        /- sst: 1$/a\          sd: '"$SD"'
    }' $CONFIG_DIR/amf.yaml
fi

# Patch nrf.yaml
log_info "Patching nrf.yaml..."
sed -i "s/mcc: 999/mcc: $MCC/g" $CONFIG_DIR/nrf.yaml
sed -i "s/mnc: 70/mnc: $MNC/g" $CONFIG_DIR/nrf.yaml

# Patch smf.yaml
log_info "Patching smf.yaml..."

# Change pfcp server address
sed -i '/^  pfcp:/,/^  gtpc:/ s/address: 127\.0\.0\.4/address: '"$VM1_IP"'/' $CONFIG_DIR/smf.yaml

# Change pfcp client upf address
sed -i '/^  pfcp:/,/^  gtpc:/ s/address: 127\.0\.0\.7/address: '"$VM2_IP"'/' $CONFIG_DIR/smf.yaml

# Add dnn to pfcp client upf
if ! sed -n '/^  pfcp:/,/^  gtpc:/p' $CONFIG_DIR/smf.yaml | grep -q "dnn:"; then
    sed -i '/^  pfcp:/,/^  gtpc:/ {
        /address: '"$VM2_IP"'/a\          dnn: '"$DNN"'
    }' $CONFIG_DIR/smf.yaml
fi

# Change gtpu server address
sed -i '/^  gtpu:/,/^  metrics:/ s/address: 127\.0\.0\.4/address: '"$VM1_IP"'/' $CONFIG_DIR/smf.yaml

# Add dnn to session subnet
if ! sed -n '/^  session:/,/^  dns:/p' $CONFIG_DIR/smf.yaml | grep -q "dnn:"; then
    sed -i '/^  session:/,/^  dns:/ {
        /gateway: 10\.45\.0\.1/a\      dnn: '"$DNN"'
    }' $CONFIG_DIR/smf.yaml
fi

# Remove IPv6 session subnet and gateway
sed -i '/^  session:/,/^  dns:/ {
    /- subnet: 2001:db8:cafe/d
    /gateway: 2001:db8:cafe/d
}' $CONFIG_DIR/smf.yaml

# Remove IPv6 DNS entries
sed -i '/^  dns:/,/^  mtu:/ {
    /- 2001:4860:4860/d
}' $CONFIG_DIR/smf.yaml

# Comment out freeDiameter line
sed -i 's/^  freeDiameter:/#  freeDiameter:/' $CONFIG_DIR/smf.yaml

# Patch nssf.yaml
log_info "Patching nssf.yaml..."

# Add SD to nsi s_nssai
if ! sed -n '/^      nsi:/,/^      [a-z]/p' $CONFIG_DIR/nssf.yaml | grep -q "sd:"; then
    sed -i '0,/^            sst: 1$/{s/^            sst: 1$/            sst: 1\n            sd: '"$SD"'/}' $CONFIG_DIR/nssf.yaml
fi

log_info "Configuration files patched."

# ============================================
# 5. Node.js and WebUI Installation
# ============================================
log_info "Installing Node.js..."

sudo mkdir -p /etc/apt/keyrings
curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key | sudo gpg --dearmor -o /etc/apt/keyrings/nodesource.gpg --yes

NODE_MAJOR=20
echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_$NODE_MAJOR.x nodistro main" | sudo tee /etc/apt/sources.list.d/nodesource.list

sudo apt update
sudo apt install -y nodejs

log_info "Installing Open5GS WebUI..."
curl -fsSL https://open5gs.org/open5gs/assets/webui/install | sudo -E bash -

# Configure WebUI to bind to external IP
log_info "Configuring WebUI binding address..."

sudo tee /etc/systemd/system/open5gs-webui.service > /dev/null << EOF
[Unit]
Description=Open5GS WebUI
After=network.target

[Service]
Type=simple
WorkingDirectory=/usr/lib/node_modules/open5gs
Environment=NODE_ENV=production
Environment=HOSTNAME=${VM1_IP}
Environment=PORT=${WEBUI_PORT}
ExecStart=/usr/bin/node server/index.js
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable open5gs-webui
sudo systemctl restart open5gs-webui

log_info "WebUI installed and configured."

# ============================================
# 6. Create Startup Scripts
# ============================================
log_info "Creating startup scripts..."

cat > $HOME/start_5gc_cplane.sh << 'STARTUP'
#!/bin/bash
INSTALL_DIR="$HOME/open5gs"
cd $INSTALL_DIR

echo "Starting 5GC Control Plane..."

./install/bin/open5gs-nrfd &
sleep 2
./install/bin/open5gs-scpd &
sleep 2
./install/bin/open5gs-amfd &
sleep 2
./install/bin/open5gs-smfd &
./install/bin/open5gs-ausfd &
./install/bin/open5gs-udmd &
./install/bin/open5gs-udrd &
./install/bin/open5gs-pcfd &
./install/bin/open5gs-nssfd &
./install/bin/open5gs-bsfd &

echo "5GC Control Plane services started."
STARTUP

chmod +x $HOME/start_5gc_cplane.sh

cat > $HOME/stop_5gc_cplane.sh << 'STOPSCRIPT'
#!/bin/bash
echo "Stopping 5GC Control Plane..."
pkill -f open5gs-nrfd
pkill -f open5gs-scpd
pkill -f open5gs-amfd
pkill -f open5gs-smfd
pkill -f open5gs-ausfd
pkill -f open5gs-udmd
pkill -f open5gs-udrd
pkill -f open5gs-pcfd
pkill -f open5gs-nssfd
pkill -f open5gs-bsfd
echo "5GC Control Plane services stopped."
STOPSCRIPT

chmod +x $HOME/stop_5gc_cplane.sh

# ============================================
# Summary
# ============================================
echo ""
echo "========================================"
log_info "5GC Control Plane Installation Complete!"
echo "========================================"
echo ""
echo "IMPORTANT: Register subscriber via WebUI before testing!"
echo ""
echo "Subscriber Information:"
echo "  IMSI: ${IMSI}"
echo "  Key (K): ${KEY}"
echo "  OPc: ${OPC}"
echo "  DNN: ${DNN}, Type: IPv4"
echo "  SST: ${SST}, SD: ${SD}"
echo ""
echo "WebUI: http://${VM1_IP}:${WEBUI_PORT}/"
echo "  Username: admin"
echo "  Password: 1423"
echo "You can change the password in Account Menu."
echo ""
echo "Commands:"
echo "  Start: ~/start_5gc_cplane.sh"
echo "  Stop:  ~/stop_5gc_cplane.sh"
echo ""
