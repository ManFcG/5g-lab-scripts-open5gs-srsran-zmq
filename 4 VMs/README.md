# 4 VMs 5G Lab Deploy Scripts: Open5GS 5GC & srsRAN with ZeroMQ - With C-Plane and U-Plane Separated

Automated deployment scripts for Open5GS 5GC and srsRAN using a ZeroMQ-based simulation environment with Internet access.

## Tested Environment

Tested on Proxmox VE with CPU type set to `host`.

| Script | Role | Tested OS | Resources |
|:-------|:-----|:----------|:----------------------|
| `vm1_5gc_cplane.sh` | 5GC C-Plane | Ubuntu 24.04 | 1 vCPU / 2 GB RAM / 20 GB HDD |
| `vm2_5gc_uplane.sh` | 5GC U-Plane | Ubuntu 24.04 | 1 vCPU / 1 GB RAM / 20 GB HDD |
| `vm3_gnb.sh` | gNodeB (RAN) | Ubuntu 24.04 | 4 vCPUs / 4 GB RAM / 10 GB HDD |
| `vm4_ue.sh` | UE | Ubuntu 22.04 | 1 vCPU / 2 GB RAM / 10 GB HDD |

> **Note:** VM4 (UE) uses Ubuntu 22.04 due to [srsRAN 4G compiling issues](https://github.com/srsran/srsRAN_4G/issues/1339)

## Overview

| File | Purpose |
|:-----|:--------|
| `config.env` | **Main configuration file** - Edit this to customize your deployment |
| `vm1_5gc_cplane.sh` | 5GC Control Plane (AMF, SMF, NRF, etc.) |
| `vm2_5gc_uplane.sh` | 5GC User Plane (UPF) |
| `vm3_gnb.sh` | gNodeB (RAN) |
| `vm4_ue.sh` | srsUE (User Equipment) |

## Configuration

**Before deploying, edit `config.env`** to match your environment:

```bash
# VM IP Addresses
VM1_IP="172.16.0.50"      # Open5GS 5GC C-Plane
VM2_IP="172.16.0.51"      # Open5GS 5GC U-Plane
VM3_IP="172.16.0.60"      # srsRAN Project gNodeB (RAN)
VM4_IP="172.16.0.61"      # srsUE (UE)

# PLMN Configuration
MCC="001"
MNC="01"

# Subscriber Configuration
IMSI="001010000000000"
KEY="465B5CE8B199B49FAA5F0A2EE238A6BC"
OPC="E8ED289DEBA952E4283B54E88E6183CA"

# ... see config.env for all options
```

The scripts will:
- **Patch existing config files** using `sed`
- Download reference configs from official sources when needed
- Apply only the necessary changes

## Quick Start

### 1. Deploy Scripts to VMs

Copy the config file **AND** the appropriate script to each VM:

```bash
# From your local machine copy config.env to ALL VMs
scp config.env vm1_5gc_cplane.sh user@172.16.0.50:~/
scp config.env vm2_5gc_uplane.sh user@172.16.0.51:~/
scp config.env vm3_gnb.sh user@172.16.0.60:~/
scp config.env vm4_ue.sh user@172.16.0.61:~/
```

### 2. Run Installation Scripts

Execute each script on its respective VM (can run in parallel):

**VM1 (C-Plane):**
```bash
chmod +x vm1_5gc_cplane.sh
sudo ./vm1_5gc_cplane.sh
```

**VM2 (U-Plane):**
```bash
chmod +x vm2_5gc_uplane.sh
sudo ./vm2_5gc_uplane.sh
```

**VM3 (gNodeB):**
```bash
chmod +x vm3_gnb.sh
sudo ./vm3_gnb.sh
```

**VM4 (UE):**
```bash
chmod +x vm4_ue.sh
sudo ./vm4_ue.sh
```

### 3. Register Subscriber

Before starting the UE, register the subscriber via WebUI.

The values below come from your `config.env`:

1. Access: `http://<VM1_IP>:<WEBUI_PORT>/`
2. Login: `admin` / `1423`
3. Add subscriber with:
   - **IMSI:** (from `config.env`)
   - **Key (K):** (from `config.env`)
   - **OPc:** (from `config.env`)
   - **DNN:** (from `config.env`)
   - **SST:** (from `config.env`)
   - **SD:** (from `config.env`)

### 4. Start the Network (In Order)
First start VM1, then proceed once the script has completed and the 5GC services are running.

**1. Start 5GC Control Plane (VM1):**
```bash
~/start_5gc_cplane.sh
```

**2. Start 5GC User Plane (VM2):**
```bash
~/start_5gc_uplane.sh
```

**3. Start gNodeB (VM3):**
```bash
~/start_gnb.sh
```
Wait for: `N2: Connection to AMF on 172.16.0.50:38412 completed`

**4. Start UE (VM4):**
```bash
~/start_ue.sh
```
Wait for: `PDU Session Establishment successful. IP: 10.45.0.x`

## Generated Helper Scripts

Each installation script creates helper scripts in the home directory:

| VM | Start Script | Stop Script |
|:---|:-------------|:------------|
| VM1 | `~/start_5gc_cplane.sh` | `~/stop_5gc_cplane.sh` |
| VM2 | `~/start_5gc_uplane.sh` | `~/stop_5gc_uplane.sh` |
| VM3 | `~/start_gnb.sh` | `~/stop_gnb.sh` |
| VM4 | `~/start_ue.sh` | `~/stop_ue.sh` |

Background start scripts are also available: `~/start_gnb_background.sh`, `~/start_ue_background.sh`

## Configuration Files Location

| Component | Config Location |
|:----------|:----------------|
| Open5GS (C-Plane) | `~/open5gs/install/etc/open5gs/*.yaml` |
| Open5GS (U-Plane) | `~/open5gs/install/etc/open5gs/upf.yaml` |
| gNodeB | `~/gnb_config/gnb_zmq.yaml` |
| UE | `~/ue_config/ue_zmq.conf` |

## Testing Connectivity

Once the UE is connected, test from VM4:

```bash
# Ping through the tunnel interface
ping -I tun_srsue 8.8.8.8

# Or use the assigned IP
ping -I 10.45.0.2 8.8.8.8
```

## Troubleshooting

### Check Logs

```bash
# 5GC logs (VM1/VM2)
tail -f /var/log/open5gs/*.log

# gNB logs (VM3)
tail -f /tmp/gnb.log

# UE logs (VM4)
tail -f /tmp/ue.log
```

### Common Issues

1. **UE can't connect**: Verify that the subscriber is registered in the WebUI
2. **gNB can't reach AMF**: Check network connectivity between VM3 and VM1
3. **No IP assigned to UE**: Verify that the UPF is running and the ogstun interface is up on VM2
4. **AVX CPU instructions**: Ensure that AVX CPU instructions are available (Proxmox: set CPU type to `host`)
