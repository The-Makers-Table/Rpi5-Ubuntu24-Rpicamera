#!/bin/bash
# =============================================================================
#  install.sh — Full setup for RPi5 Camera Module 3 on Ubuntu 24.04 Desktop
#  Run with: sudo bash scripts/install.sh
# =============================================================================

set -e
BOLD='\033[1m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
banner() { echo -e "\n${CYAN}${BOLD}=== $1 ===${NC}\n"; }
info()   { echo -e "  ${GREEN}[INFO]${NC} $1"; }
warn()   { echo -e "  ${YELLOW}[WARN]${NC} $1"; }

# ── STEP 1: Add PPA ───────────────────────────────────────────────────────────
banner "STEP 1: Adding pi5-camera PPA"
sudo add-apt-repository -y ppa:manajev/pi5-camera
sudo apt update
info "✅ PPA added."

# ── STEP 2: Resolve dpkg conflict & install packages ─────────────────────────
banner "STEP 2: Installing libcamera-rpi & rpicam-apps-rpi"

# Ubuntu 24.04 ships libcamera-tools 0.2.0 which owns /usr/bin/cam.
# libcamera-rpi from the PPA also ships /usr/bin/cam — dpkg blocks it.
# --force-overwrite lets the PPA version take ownership cleanly.
DEB="/var/cache/apt/archives/libcamera-rpi_0.7.1-1~ppa202604290905~ubuntu24.04.1_arm64.deb"
if [ ! -f "$DEB" ]; then
    info "Downloading libcamera-rpi..."
    sudo apt-get install -y --download-only libcamera-rpi 2>/dev/null || true
fi

if [ -f "$DEB" ]; then
    info "Force-installing libcamera-rpi (overrides upstream libcamera-tools)..."
    sudo dpkg -i --force-overwrite "$DEB"
else
    warn "DEB not cached — trying direct force install..."
    sudo apt-get -o Dpkg::Options::="--force-overwrite" install -y libcamera-rpi
fi

sudo apt --fix-broken install -y
sudo dpkg --configure -a
sudo apt install -y rpicam-apps-rpi
info "✅ Camera stack installed."

# ── STEP 3: User permissions ──────────────────────────────────────────────────
banner "STEP 3: Adding $USER to video group"
sudo usermod -a -G video "$USER"
info "✅ User added to video group."

# ── STEP 4: Python dependencies ───────────────────────────────────────────────
banner "STEP 4: Installing Python dependencies"
sudo apt install -y python3-libcamera python3-prctl libatlas-base-dev
pip3 install picamera2 ultralytics --break-system-packages
info "✅ Python packages installed."

# ── STEP 5: PATH fix ──────────────────────────────────────────────────────────
banner "STEP 5: Patching PATH and LD_LIBRARY_PATH"
BASHRC="$HOME/.bashrc"

if ! grep -qF "/.local/bin" "$BASHRC"; then
    echo 'export PATH=$PATH:/home/'"$USER"'/.local/bin' >> "$BASHRC"
    info "PATH updated."
fi

if ! grep -qF "libpisp fix" "$BASHRC"; then
    echo "" >> "$BASHRC"
    echo "# RPI5 Camera: prevent ROS 2 from shadowing libpisp.so.1" >> "$BASHRC"
    echo 'export LD_LIBRARY_PATH=/usr/lib/aarch64-linux-gnu:${LD_LIBRARY_PATH}' >> "$BASHRC"
    info "LD_LIBRARY_PATH updated."
fi

# ── DONE ──────────────────────────────────────────────────────────────────────
banner "✅ Installation Complete"
echo -e "  ${BOLD}IMPORTANT: Reboot before running the camera.${NC}"
echo ""
echo "  After reboot:"
echo "    1. Verify camera:  cam -l"
echo "    2. Run detection:  python3 person_detection.py"
echo ""
echo -e "  Run: ${BOLD}sudo reboot${NC}"
