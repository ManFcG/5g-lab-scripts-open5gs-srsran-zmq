#!/bin/bash
#
# VM2: Open5GS 5GC U-Plane Setup Script
#
# This script:
# - Installs Open5GS UPF
# - Patches existing config files
# - Configures network (TUN interface, NAT)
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

log_info "Starting Open5GS 5GC U-Plane installation..."
log_info "Using configuration:"
log_info "  U-Plane IP: $VM2_IP"
log_info "  Data Network: $DN_SUBNET (Gateway: $DN_GATEWAY)"

# ============================================
# 1. Install Build Dependencies
# ============================================
log_info "Installing build dependencies..."

sudo apt update
sudo apt install -y \
    python3-pip python3-setuptools python3-wheel \
    ninja-build build-essential flex bison git cmake \
    libsctp-dev libgnutls28-dev libgcrypt-dev libssl-dev \
    libmongoc-dev libbson-dev libyaml-dev libnghttp2-dev \
    libmicrohttpd-dev libcurl4-gnutls-dev libtins-dev \
    libtalloc-dev meson iptables

if apt-cache show libidn-dev > /dev/null 2>&1; then
    sudo apt-get install -y --no-install-recommends libidn-dev
else
    sudo apt-get install -y --no-install-recommends libidn11-dev
fi

log_info "Build dependencies installed."

# ============================================
# 2. Clone and Build Open5GS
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
# 3. Configure Network Settings
# ============================================
log_info "Configuring network settings..."

# Enable IP forwarding
if ! grep -q "^net.ipv4.ip_forward=1" /etc/sysctl.conf; then
    echo "net.ipv4.ip_forward=1" | sudo tee -a /etc/sysctl.conf
fi
sudo sysctl -p

# Create network setup script
cat > $HOME/setup_network.sh << EOF
#!/bin/bash
# Setup TUN interface and NAT for UPF

# Create TUN interface
sudo ip tuntap add name ${TUN_IF_UPF} mode tun 2>/dev/null || true
sudo ip addr add ${DN_GATEWAY}/16 dev ${TUN_IF_UPF} 2>/dev/null || true
sudo ip link set ${TUN_IF_UPF} up

# Configure NAT
sudo iptables -t nat -C POSTROUTING -s ${DN_SUBNET} ! -o ${TUN_IF_UPF} -j MASQUERADE 2>/dev/null || \
sudo iptables -t nat -A POSTROUTING -s ${DN_SUBNET} ! -o ${TUN_IF_UPF} -j MASQUERADE

echo "Network setup complete."
echo "  TUN Interface: ${TUN_IF_UPF}"
echo "  Subnet: ${DN_SUBNET}"
echo "  Gateway: ${DN_GATEWAY}"
EOF

chmod +x $HOME/setup_network.sh
$HOME/setup_network.sh

log_info "Network configured."

# ============================================
# 4. Patch Open5GS Configuration Files
# ============================================
log_info "Patching UPF configuration..."

CONFIG_DIR="$HOME/open5gs/install/etc/open5gs"

# Patch upf.yaml
# Change PFCP server address
sed -i "s/address: 127.0.0.7/address: $VM2_IP/g" $CONFIG_DIR/upf.yaml

# Add dnn and dev to session
if ! grep -A4 "subnet: 10.45.0.0" $CONFIG_DIR/upf.yaml | grep -q "dnn:"; then
    sed -i "/gateway: 10.45.0.1/a\\      dnn: $DNN\n      dev: $TUN_IF_UPF" $CONFIG_DIR/upf.yaml
fi

# Comment out IPv6 session subnet
sed -i 's/^    - subnet: 2001:db8:cafe/    #- subnet: 2001:db8:cafe/' $CONFIG_DIR/upf.yaml
sed -i 's/^      gateway: 2001:db8:cafe/    #  gateway: 2001:db8:cafe/' $CONFIG_DIR/upf.yaml

log_info "UPF configuration patched."

# ============================================
# 5. Create Startup Scripts
# ============================================
log_info "Creating startup scripts..."

cat > $HOME/start_5gc_uplane.sh << 'STARTUP'
#!/bin/bash
INSTALL_DIR="$HOME/open5gs"

echo "Setting up network..."
$HOME/setup_network.sh

echo "Starting UPF..."
cd $INSTALL_DIR
./install/bin/open5gs-upfd &

echo "5GC User Plane started."
STARTUP

chmod +x $HOME/start_5gc_uplane.sh

cat > $HOME/stop_5gc_uplane.sh << 'STOPSCRIPT'
#!/bin/bash
echo "Stopping UPF..."
pkill -f open5gs-upfd
echo "5GC User Plane stopped."
STOPSCRIPT

chmod +x $HOME/stop_5gc_uplane.sh

# ============================================
# 6. Create systemd service
# ============================================
log_info "Creating systemd service for persistent network config..."

sudo tee /etc/systemd/system/ogstun.service > /dev/null << EOF
[Unit]
Description=Open5GS TUN Interface Setup
After=network.target

[Service]
Type=oneshot
ExecStart=/bin/bash -c 'ip tuntap add name ${TUN_IF_UPF} mode tun; ip addr add ${DN_GATEWAY}/16 dev ${TUN_IF_UPF}; ip link set ${TUN_IF_UPF} up; iptables -t nat -A POSTROUTING -s ${DN_SUBNET} ! -o ${TUN_IF_UPF} -j MASQUERADE'
ExecStop=/bin/bash -c 'ip link set ${TUN_IF_UPF} down; ip tuntap del name ${TUN_IF_UPF} mode tun'
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable ogstun.service

# ============================================
# Summary
# ============================================
echo ""
echo "========================================"
log_info "5GC User Plane Installation Complete!"
echo "========================================"
echo ""
echo "Configuration:"
echo "  UPF Address: ${VM2_IP}"
echo "  Data Network: ${DN_SUBNET}"
echo "  Gateway: ${DN_GATEWAY}"
echo "  TUN Interface: ${TUN_IF_UPF}"
echo ""
echo "Commands:"
echo "  Start: ~/start_5gc_uplane.sh"
echo "  Stop:  ~/stop_5gc_uplane.sh"
echo ""
