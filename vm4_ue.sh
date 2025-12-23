#!/bin/bash
#
# VM4: srsUE Setup Script
#
# This script:
# - Installs srsRAN 4G (UE component)
# - Downloads the default config and patches it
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

log_info "Starting srsUE installation..."
log_info "Using configuration:"
log_info "  UE IP: $VM4_IP"
log_info "  gNB IP: $VM3_IP"
log_info "  IMSI: $IMSI"

# ============================================
# Step 1: Install Dependencies
# ============================================
log_info "Installing dependencies..."

sudo apt update
sudo apt install -y \
    build-essential cmake \
    libfftw3-dev libmbedtls-dev \
    libboost-program-options-dev libconfig++-dev \
    libsctp-dev libzmq3-dev \
    git

log_info "Dependencies installed."

# ============================================
# Step 2: Clone and Build srsRAN 4G
# ============================================
log_info "Cloning srsRAN 4G..."

cd $HOME

if [ -d "srsRAN_4G" ]; then
    log_warn "srsRAN 4G directory already exists. Skipping clone..."
else
    git clone https://github.com/srsran/srsRAN_4G.git
fi

cd srsRAN_4G

log_info "Building srsRAN 4G (this may take a while)..."

mkdir -p build
cd build
cmake ../ -DENABLE_EXPORT=ON -DENABLE_ZEROMQ=ON
make -j$(nproc)

sudo cp $(pwd)/srsue/src/srsue /usr/bin/srsue

log_info "srsRAN 4G built successfully."

# ============================================
# Step 3: Download and Patch Configuration
# ============================================
log_info "Creating UE configuration..."

CONFIG_DIR="$HOME/ue_config"
mkdir -p $CONFIG_DIR

log_info "Downloading reference configuration from srsRAN docs..."
if ! wget -q -O $CONFIG_DIR/ue_zmq.conf "$UE_ZMQ_CONFIG_URL"; then
    log_error "Failed to download UE config from: $UE_ZMQ_CONFIG_URL"
    exit 1
fi

log_info "Patching UE configuration..."

# Patch ZeroMQ device_args
sed -i "s|tx_port=tcp://127.0.0.1:2001|tx_port=tcp://${VM4_IP}:${ZMQ_UE_TX_PORT}|" $CONFIG_DIR/ue_zmq.conf
sed -i "s|rx_port=tcp://127.0.0.1:2000|rx_port=tcp://${VM3_IP}:${ZMQ_GNB_TX_PORT}|" $CONFIG_DIR/ue_zmq.conf

# Patch USIM credentials
sed -i "s/^opc.*/opc  = ${OPC}/" $CONFIG_DIR/ue_zmq.conf
sed -i "s/^k.*/k    = ${KEY}/" $CONFIG_DIR/ue_zmq.conf
sed -i "s/^imsi.*/imsi = ${IMSI}/" $CONFIG_DIR/ue_zmq.conf
sed -i "s/^imei.*/imei = ${IMEI}/" $CONFIG_DIR/ue_zmq.conf

# Patch APN/DNN
sed -i "s/^apn = .*/apn = ${DNN}/" $CONFIG_DIR/ue_zmq.conf

# Comment out netns (run in default namespace)
sed -i "s/^netns = .*/#netns = ue1/" $CONFIG_DIR/ue_zmq.conf

# Update TUN interface name
sed -i "s/^ip_devname = .*/ip_devname = ${TUN_IF_UE}/" $CONFIG_DIR/ue_zmq.conf

log_info "Configuration patched."

# ============================================
# Step 4: Create Startup Scripts
# ============================================
log_info "Creating startup scripts..."

cat > $HOME/start_ue.sh << STARTUP
#!/bin/bash
CONFIG_DIR="\$HOME/ue_config"

echo "Starting srsUE..."
echo "IMSI: ${IMSI}"
echo "APN/DNN: ${DNN}"
echo "ZeroMQ TX: tcp://${VM4_IP}:${ZMQ_UE_TX_PORT}"
echo "ZeroMQ RX: tcp://${VM3_IP}:${ZMQ_GNB_TX_PORT}"
echo ""

sudo srsue \$CONFIG_DIR/ue_zmq.conf
STARTUP

chmod +x $HOME/start_ue.sh

cat > $HOME/start_ue_background.sh << 'BGSTARTUP'
#!/bin/bash
CONFIG_DIR="$HOME/ue_config"

echo "Starting srsUE in background..."
sudo nohup srsue $CONFIG_DIR/ue_zmq.conf > /tmp/ue_output.log 2>&1 &
echo "srsUE started. PID: $!"
echo "Log file: /tmp/ue_output.log"
BGSTARTUP

chmod +x $HOME/start_ue_background.sh

cat > $HOME/stop_ue.sh << 'STOPSCRIPT'
#!/bin/bash
echo "Stopping srsUE..."
sudo pkill -f "srsue"
echo "srsUE stopped."
STOPSCRIPT

chmod +x $HOME/stop_ue.sh

# ============================================
# Summary
# ============================================
echo ""
echo "========================================"
log_info "srsUE Installation Complete!"
echo "========================================"
echo ""
echo "Subscriber:"
echo "  IMSI: ${IMSI}"
echo "  Key: ${KEY}"
echo "  OPc: ${OPC}"
echo "  DNN: ${DNN}"
echo ""
echo "ZeroMQ:"
echo "  TX: tcp://${VM4_IP}:${ZMQ_UE_TX_PORT}"
echo "  RX: tcp://${VM3_IP}:${ZMQ_GNB_TX_PORT}"
echo ""
echo "TUN Interface: ${TUN_IF_UE}"
echo ""
echo "Commands:"
echo "  Start (foreground): ~/start_ue.sh"
echo "  Start (background): ~/start_ue_background.sh"
echo "  Stop: ~/stop_ue.sh"
echo ""
echo "Config: $CONFIG_DIR/ue_zmq.conf"
echo ""
echo "IMPORTANT: Register subscriber in Open5GS WebUI first!"
echo ""
