# 5G Lab Deploy Scripts: Open5GS 5GC & srsRAN with ZeroMQ

[![Open5GS](https://img.shields.io/badge/Open5GS-v2.7.6-blue)](https://open5gs.org/)
[![srsRAN Project](https://img.shields.io/badge/srsRAN_Project-release__25__04-green)](https://www.srsran.com/)
[![srsRAN 4G](https://img.shields.io/badge/srsRAN_4G-latest-orange)](https://github.com/srsran/srsRAN_4G)

Automated deployment scripts for setting up a complete 5G network lab using **Open5GS** (5G Core) and **srsRAN** (gNodeB + UE) with **ZeroMQ**-based RF simulation.

## Architecture Options

This repository provides two deployment configurations:

| Configuration | Description |
|:--------------|:------------|
| [**3 VMs**](3%20VMs/) | All-in-one 5GC (C-Plane + U-Plane combined) |
| [**4 VMs**](4%20VMs/) | Separated 5GC (C-Plane and U-Plane on different VMs) |

## Quick Start

### 1. Choose Your Configuration

Navigate to the appropriate folder based on your needs:
- **3 VMs**: Simpler setup with combined 5GC
- **4 VMs**: Distributed setup with separated control and user planes

### 2. Configure Your Environment

Edit `config.env` in your chosen folder:

```bash
# VM IP Addresses
VM1_IP="172.16.0.50"      # 5GC (or C-Plane)
VM2_IP="172.16.0.60"      # gNodeB (or U-Plane in 4 VMs)
VM3_IP="172.16.0.61"      # UE (or gNodeB in 4 VMs)

# Subscriber Configuration
IMSI="001010000000000"
KEY="465B5CE8B199B49FAA5F0A2EE238A6BC"
OPC="E8ED289DEBA952E4283B54E88E6183CA"
```

### 3. Deploy & Run

See the detailed README in each configuration folder:
- [3 VMs Setup Guide](3%20VMs/README.md)
- [4 VMs Setup Guide](4%20VMs/README.md)

## Requirements

### Hardware (Tested Environment)

Tested on **Proxmox VE** with CPU type set to `host` (required for AVX instructions).

| Role | OS | vCPUs | RAM | Storage |
|:-----|:---|:------|:----|:--------|
| 5GC / C-Plane | Ubuntu 24.04 | 1 | 2 GB | 20 GB |
| U-Plane (4 VMs only) | Ubuntu 24.04 | 1 | 1 GB | 20 GB |
| gNodeB | Ubuntu 24.04 | 4 | 4 GB | 10 GB |
| UE | Ubuntu 22.04* | 1 | 2 GB | 10 GB |

> **\*** UE uses Ubuntu 22.04 due to [srsRAN 4G compilation issues on newer Ubuntu](https://github.com/srsran/srsRAN_4G/issues/1339)

### Network Requirements

- All VMs must be able to communicate with each other
- VM hosting UPF needs internet access for NAT

## What Gets Installed

| Component | Version | Description |
|:----------|:--------|:------------|
| **Open5GS** | v2.7.6 | 5G Core Network |
| **srsRAN Project** | release_25_04 | 5G gNodeB (srs_gnb) |
| **srsRAN 4G** | Latest | 5G UE (srsue) |
| **MongoDB** | 8.0 | Database for Open5GS |
| **Node.js** | 20.x | For Open5GS WebUI |

## Repository Structure

```
.
├── 3 VMs/                    # 3 VMs deployment configuration
│   ├── config.env            # Main configuration file
│   ├── README.md             # Detailed setup guide
│   ├── vm1_5gc.sh            # 5GC installation script
│   ├── vm2_gnb.sh            # gNodeB installation script
│   └── vm3_ue.sh             # UE installation script
│
├── 4 VMs/                    # 4 VMs deployment configuration
│   ├── config.env            # Main configuration file
│   ├── README.md             # Detailed setup guide
│   ├── vm1_5gc_cplane.sh     # 5GC C-Plane installation script
│   ├── vm2_5gc_uplane.sh     # 5GC U-Plane installation script
│   ├── vm3_gnb.sh            # gNodeB installation script
│   └── vm4_ue.sh             # UE installation script
│
└── README.md                 # This file
```

## Troubleshooting

### Common Issues

| Issue | Solution |
|:------|:---------|
| **UE can't connect** | Register subscriber in WebUI first |
| **gNB can't reach AMF** | Check network connectivity and firewall |
| **No IP assigned** | Verify UPF is running and ogstun is up |

### Useful Commands

```bash
# View logs
tail -f /var/log/open5gs/*.log    # 5GC
tail -f /tmp/gnb.log              # gNodeB
tail -f /tmp/ue.log               # UE

# Test connectivity (from UE)
ping -I tun_srsue 8.8.8.8
```

## Resources

- [Open5GS Documentation](https://open5gs.org/open5gs/docs/)
- [srsRAN Project Documentation](https://docs.srsran.com/projects/project/en/latest/)
- [srsRAN 4G Documentation](https://docs.srsran.com/projects/4g/en/latest/)
- [ZeroMQ-based Setup Tutorial](https://docs.srsran.com/projects/project/en/latest/tutorials/source/srsUE/source/index.html#zeromq-based-setup)

## License

This project is open source. Feel free to use, modify, and distribute.

## Contributing

Contributions are welcome! Please feel free to submit a Pull Request.

