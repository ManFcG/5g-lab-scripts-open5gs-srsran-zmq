#!/bin/bash
#
# VM3: srsRAN Project gNodeB (RAN) Setup Script
#
# This script:
# - Installs srsRAN Project (gNB)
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

log_info "Starting srsRAN Project gNB installation..."
log_info "Using configuration:"
log_info "  gNB IP: $VM3_IP"
log_info "  AMF IP: $VM1_IP"
log_info "  UE IP: $VM4_IP"
log_info "  PLMN: $PLMN"

# ============================================
# 1. Install Dependencies
# ============================================
log_info "Installing dependencies..."

sudo apt update
sudo apt install -y \
    cmake make gcc g++ pkg-config \
    libfftw3-dev libmbedtls-dev libsctp-dev \
    libyaml-cpp-dev libgtest-dev libzmq3-dev \
    unzip wget

log_info "Dependencies installed."

# ============================================
# 2. Download and Build srsRAN Project
# ============================================
log_info "Downloading srsRAN Project..."

cd $HOME

if [ -d "srsRAN_Project-${SRSRAN_PROJECT_VERSION}" ]; then
    log_warn "srsRAN Project directory already exists. Skipping download..."
else
    rm -f "${SRSRAN_PROJECT_VERSION}.zip"
    wget "https://github.com/srsran/srsRAN_Project/archive/refs/tags/${SRSRAN_PROJECT_VERSION}.zip"
    unzip "${SRSRAN_PROJECT_VERSION}.zip"
fi

cd "srsRAN_Project-${SRSRAN_PROJECT_VERSION}"

log_info "Building srsRAN Project (this may take a while)..."

mkdir -p build
cd build
cmake ../ -DENABLE_EXPORT=ON -DENABLE_ZEROMQ=ON
make -j$(nproc)

sudo cp $(pwd)/apps/gnb/gnb /usr/bin/gnb

log_info "srsRAN Project built successfully."

# ============================================
# 3. Download and Patch Configuration
# ============================================
log_info "Creating gNodeB configuration..."

CONFIG_DIR="$HOME/gnb_config"
mkdir -p $CONFIG_DIR

log_info "Downloading reference configuration from srsRAN docs..."
if ! wget -q -O $CONFIG_DIR/gnb_zmq.yaml "$GNB_ZMQ_CONFIG_URL"; then
    log_error "Failed to download gNB config from: $GNB_ZMQ_CONFIG_URL"
    exit 1
fi

log_info "Patching gNodeB configuration..."

# Add gnb_id at the top
if ! grep -q "^gnb_id:" $CONFIG_DIR/gnb_zmq.yaml; then
    sed -i "1i gnb_id: ${GNB_ID}\n" $CONFIG_DIR/gnb_zmq.yaml
fi

# Patch AMF address
sed -i "s/addr: 10.53.1.2/addr: ${VM1_IP}/" $CONFIG_DIR/gnb_zmq.yaml
sed -i "s/addr: 127.0.0.1/addr: ${VM1_IP}/" $CONFIG_DIR/gnb_zmq.yaml

# Patch bind address
sed -i "s/bind_addr: 10.53.1.1/bind_addr: ${VM3_IP}/" $CONFIG_DIR/gnb_zmq.yaml
sed -i "s/bind_addr: 127.0.0.1/bind_addr: ${VM3_IP}/" $CONFIG_DIR/gnb_zmq.yaml

# Patch TAC
sed -i "s/tac: 7/tac: ${TAC}/g" $CONFIG_DIR/gnb_zmq.yaml

# Add SD to slice support
if ! grep -q "sd:" $CONFIG_DIR/gnb_zmq.yaml; then
    sed -i "/sst: 1/a\\                sd: ${SD_INT}" $CONFIG_DIR/gnb_zmq.yaml
fi

# Patch ZeroMQ device_args
sed -i "s|tx_port=tcp://127.0.0.1:2000|tx_port=tcp://${VM3_IP}:${ZMQ_GNB_TX_PORT}|" $CONFIG_DIR/gnb_zmq.yaml
sed -i "s|rx_port=tcp://127.0.0.1:2001|rx_port=tcp://${VM4_IP}:${ZMQ_UE_TX_PORT}|" $CONFIG_DIR/gnb_zmq.yaml

# Add cu_up section for N3 binding
if ! grep -q "^cu_up:" $CONFIG_DIR/gnb_zmq.yaml; then
    # Insert cu_up section after cu_cp section
    sed -i "/inactivity_timer:/a\\
\\
cu_up:\\
  ngu:\\
    socket:\\
      - bind_addr: ${VM3_IP}" $CONFIG_DIR/gnb_zmq.yaml
fi

log_info "Configuration patched."

# ============================================
# 4. Create Startup Scripts
# ============================================
log_info "Creating startup scripts..."

cat > $HOME/start_gnb.sh << STARTUP
#!/bin/bash
CONFIG_DIR="\$HOME/gnb_config"

echo "Starting gNodeB..."
echo "AMF Address: ${VM1_IP}:${AMF_NGAP_PORT}"
echo "gNB Bind Address: ${VM3_IP}"
echo "ZeroMQ TX: tcp://${VM3_IP}:${ZMQ_GNB_TX_PORT}"
echo "ZeroMQ RX: tcp://${VM4_IP}:${ZMQ_UE_TX_PORT}"
echo ""

sudo gnb -c \$CONFIG_DIR/gnb_zmq.yaml
STARTUP

chmod +x $HOME/start_gnb.sh

cat > $HOME/start_gnb_background.sh << 'BGSTARTUP'
#!/bin/bash
CONFIG_DIR="$HOME/gnb_config"

echo "Starting gNodeB in background..."
sudo nohup gnb -c $CONFIG_DIR/gnb_zmq.yaml > /tmp/gnb_output.log 2>&1 &
echo "gNodeB started. PID: $!"
echo "Log file: /tmp/gnb_output.log"
BGSTARTUP

chmod +x $HOME/start_gnb_background.sh

cat > $HOME/stop_gnb.sh << 'STOPSCRIPT'
#!/bin/bash
echo "Stopping gNodeB..."
sudo pkill -f "gnb -c"
echo "gNodeB stopped."
STOPSCRIPT

chmod +x $HOME/stop_gnb.sh

# ============================================
# Summary
# ============================================
echo ""
echo "========================================"
log_info "gNodeB Installation Complete!"
echo "========================================"
echo ""
echo "Configuration:"
echo "  gNB ID: ${GNB_ID}"
echo "  AMF: ${VM1_IP}:${AMF_NGAP_PORT}"
echo "  gNB Bind: ${VM3_IP}"
echo "  PLMN: ${PLMN}, TAC: ${TAC}"
echo "  SST: ${SST}, SD: ${SD_INT}"
echo ""
echo "ZeroMQ:"
echo "  TX: tcp://${VM3_IP}:${ZMQ_GNB_TX_PORT}"
echo "  RX: tcp://${VM4_IP}:${ZMQ_UE_TX_PORT}"
echo ""
echo "Commands:"
echo "  Start (foreground): ~/start_gnb.sh"
echo "  Start (background): ~/start_gnb_background.sh"
echo "  Stop: ~/stop_gnb.sh"
echo ""
echo "Config: $CONFIG_DIR/gnb_zmq.yaml"
echo ""
