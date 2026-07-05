# SM768 USB Display Driver for Asahi Linux (Fedora)

Installation scripts for **USB display adapters** based on the Silicon Motion SM768 chipset on **Fedora Asahi Remix** (Apple Silicon).

Korean version: [README_KR.md](README_KR.md)

## Supported Environment

| Item | Details |
|---|---|
| OS | Fedora Asahi Remix 41+ |
| Kernel | 6.x aarch64+16k (Apple Silicon) |
| Architecture | aarch64 (ARM64) |
| Session | Wayland (KDE Plasma) |

## Supported Devices

USB display adapters using the SM768 chipset (`090c:0768`):

- WAVLINK WL-UG7602HC
- WAVLINK WL-UG6902H series
- Other USB-C/USB-A dual HDMI docks based on SM768

## Problem Description

The official Silicon Motion Linux driver (`SMIUSBDisplayManager`) includes aarch64 binaries, but the statically linked jemalloc inside does not support Asahi Linux's **16KB page size**, causing an immediate crash.

**Solution**: Preload Fedora's `jemalloc` package (which supports 16KB pages) via `LD_PRELOAD`.

## Installation

```bash
git clone https://github.com/agurrrrr/smi-asahi-installer
cd smi-asahi-installer
sudo bash install.sh
```

The script automatically handles:
1. Dependency installation (`gcc`, `dkms`, `kernel-devel`, `libdrm-devel`, `jemalloc`)
2. Driver download from the official Silicon Motion website
3. EVDI kernel module DKMS build and installation
4. aarch64 binary installation (`/opt/siliconmotion/`)
5. systemd service registration with `LD_PRELOAD=libjemalloc.so.2`
6. udev rules setup

## After Installation — Extended Display Mode

> ⚠️ In Wayland sessions, use `kscreen-doctor` instead of `xrandr`.

```bash
# Check current display status
kscreen-doctor -o

# Extend DVI-I-2 to the right
kscreen-doctor output.DVI-I-2.position.1920,0

# Verify (if current shows 3840x1080, it's successful)
xrandr | grep "Screen 0"
```

Settings are saved in `~/.config/kwinoutputconfig.json` and persist across reboots.

## Uninstallation

```bash
sudo bash uninstall.sh
```

## After Kernel Update

DKMS automatically rebuilds the module. If it fails, do it manually:

```bash
sudo dkms install evdi/$(dkms status | grep evdi | cut -d/ -f2 | cut -d, -f1) -k $(uname -r)
sudo systemctl restart smiusbdisplay
```

## Troubleshooting

```bash
# Check service status
systemctl status smiusbdisplay

# View detailed logs
journalctl -u smiusbdisplay -n 30

# Verify USB device detection
lsusb | grep "090c:0768"

# Verify EVDI module is loaded
lsmod | grep evdi
```

### Common Errors

| Error | Cause | Solution |
|---|---|---|
| `jemalloc: Unsupported system page size` | LD_PRELOAD not set | Check the service file |
| DVI-I-2 not recognized | EVDI module not loaded | Run `sudo modprobe evdi` |
| Only mirror mode, no extension | Using xrandr | Use `kscreen-doctor` instead |
| Not working after kernel update | EVDI rebuild needed | See "After Kernel Update" section above |
| Resolution capped at 1920x1080 | SMI fails to recognize high-res from monitor EDID extension block, triggering EVDI area cap (2073600=1920x1080) | install.sh automatically disables the EVDI `evdi_mode_valid()` area cap, allowing 2560x1440, 3240x2160, etc. within USB bandwidth limits |

## License

- Scripts in this repository: MIT License
- Silicon Motion driver binaries: Silicon Motion BSD 3-Clause (downloaded separately)
- EVDI kernel module: GPL v2
- libevdi / libusb: LGPL v2.1

> This script does **not** bundle the official Silicon Motion driver directly.  
> It is automatically downloaded from the [official website](https://www.siliconmotion.com/downloads/) during installation.

## Contributing

Pull requests are welcome. Especially:

- Compatibility test results for other SM768-based devices
- Test results for different Fedora versions
- Support additions for Ubuntu on ARM / Debian on ARM
