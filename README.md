# RPi5 Camera Module 3 — Ubuntu 24.04 Desktop Setup + YOLO Person Detection

> **Real-time person detection using YOLO11 on a Raspberry Pi 5 running Ubuntu 24.04 LTS (Noble Numbat, arm64) with the official Raspberry Pi Camera Module 3 (IMX708 sensor).**

---

## Table of Contents

- [Hardware Requirements](#hardware-requirements)
- [System Requirements](#system-requirements)
- [Why This Setup Is Needed](#why-this-setup-is-needed)
- [Step 1 — Physical Camera Connection](#step-1--physical-camera-connection)
- [Step 2 — Install Camera Stack](#step-2--install-camera-stack)
- [Step 3 — Reboot](#step-3--reboot)
- [Step 4 — Validate Camera](#step-4--validate-camera)
- [Step 5 — Install Python Dependencies](#step-5--install-python-dependencies)
- [Step 6 — Run Detection](#step-6--run-detection)
- [Configuration](#configuration)
- [Troubleshooting](#troubleshooting)
- [How It Works](#how-it-works)
- [Project Structure](#project-structure)

---

## Hardware Requirements

| Component | Specification |
|-----------|--------------|
| **SBC** | Raspberry Pi 5 (any RAM variant) |
| **Camera** | Raspberry Pi Camera Module 3 (IMX708 sensor — standard or wide) |
| **Cable** | 15-to-22 pin FPC ribbon cable **(Pi 5 specific — not the Pi 4 cable)** |
| **Storage** | MicroSD card or NVMe SSD (16 GB minimum) |
| **Power** | Official Raspberry Pi 27W USB-C PSU |
| **Display** | HDMI monitor (for desktop GUI) |

---

## System Requirements

| Software | Version |
|----------|---------|
| **OS** | Ubuntu 24.04 LTS Desktop (Noble Numbat, arm64) |
| **Kernel** | 6.8.x-raspi |
| **Python** | 3.12 |
| **libcamera** | 0.7.1 (from PPA — **not** the default 0.2.0) |

---

## Why This Setup Is Needed

Ubuntu 24.04's default `libcamera` package (v0.2.0) is the **upstream generic version**. It is missing:

- The `rpi/pisp` pipeline handler required by the Pi 5's RP1 I/O controller and hardware ISP (PiSP)
- The `rpi/vc4` pipeline handler for Pi 4/CM4
- IMX708 sensor IPA tuning files for the PiSP backend

Without these, `cam -l` returns empty, `rpicam-hello` fails with `no cameras available`, and `cv2.VideoCapture(0)` returns only black frames.

**The solution:** Install the `ppa:manajev/pi5-camera` PPA, which provides precompiled `libcamera-rpi` (v0.7.1) with full Pi 5 PiSP support — no manual compilation required.

---

## Step 1 — Physical Camera Connection

> ⚠️ **Power down the Pi completely before connecting the camera.**

1. Unplug the power adapter from the Pi 5
2. Locate the **CAM0** or **CAM1** connector on the Pi 5 board
3. Lift the brown locking clip (~2 mm upward)
4. Insert the ribbon cable firmly until it stops:
   - **Gold contacts face toward the Ethernet/USB ports**
   - **Blue insulation faces toward the micro-HDMI ports**
5. Press the locking clip down flat — you should feel/hear it click on both sides
6. Power the Pi back on

> ℹ️ The Pi 5 uses a **22-pin FPC connector** — different from the Pi 4's 15-pin. The Camera Module 3 ships with a Pi 5 compatible cable. A Pi 4 cable will physically fit but will not work.

---

## Step 2 — Install Camera Stack

Clone this repository and run the install script:

```bash
git clone https://github.com/<your-username>/rpi5-ubuntu-camera.git
cd rpi5-ubuntu-camera
sudo bash scripts/install.sh
```

### What the install script does

| Step | Action |
|------|--------|
| Adds PPA | `ppa:manajev/pi5-camera` — provides `libcamera-rpi 0.7.1` |
| Resolves conflict | Ubuntu ships `libcamera-tools 0.2.0` which owns `/usr/bin/cam`. The PPA version also wants `/usr/bin/cam`. Uses `dpkg --force-overwrite` to resolve. |
| Installs packages | `libcamera-rpi`, `libpisp-rpi`, `rpicam-apps-rpi` |
| Adds video group | `sudo usermod -a -G video $USER` — prevents permission errors |
| Installs Python | `picamera2`, `ultralytics` (YOLO), `opencv-python` |
| Patches `.bashrc` | Adds `/usr/lib/aarch64-linux-gnu` to `LD_LIBRARY_PATH` to prevent ROS 2 from shadowing `libpisp.so.1` |

### Or install manually (step by step)

```bash
# 1. Add PPA
sudo add-apt-repository -y ppa:manajev/pi5-camera
sudo apt update

# 2. Force-install libcamera-rpi (resolves /usr/bin/cam conflict)
sudo apt-get install -y --download-only libcamera-rpi
sudo dpkg -i --force-overwrite \
    /var/cache/apt/archives/libcamera-rpi_*.deb
sudo apt --fix-broken install -y

# 3. Install rpicam-apps
sudo apt install -y rpicam-apps-rpi

# 4. Add user to video group
sudo usermod -a -G video $USER

# 5. Install Python libcamera bindings
sudo apt install -y python3-libcamera python3-prctl libatlas-base-dev

# 6. Install Python packages
pip3 install picamera2 ultralytics --break-system-packages

# 7. Add LD_LIBRARY_PATH fix for ROS 2 users
echo 'export LD_LIBRARY_PATH=/usr/lib/aarch64-linux-gnu:${LD_LIBRARY_PATH}' \
    >> ~/.bashrc
```

---

## Step 3 — Reboot

```bash
sudo reboot
```

> ⚠️ **Reboot is mandatory.** The `video` group membership and any kernel-level changes only take effect after a full reboot.

---

## Step 4 — Validate Camera

```bash
bash scripts/validate.sh
```

Or manually:

```bash
# List detected cameras — should show 'imx708'
cam -l

# 5-second preview test (use --qt-preview for desktop GUI)
rpicam-hello -t 5000 --qt-preview

# Capture a test still
rpicam-still -o ~/test.jpg && eog ~/test.jpg
```

**Expected output of `cam -l`:**
```
[0:00:00.xxx] INFO Camera camera_manager.cpp libcamera v0.7.1
Available cameras:
1: 'imx708' (/base/axi/pcie@120000/rp1/i2c@.../imx708@1a)
```

---

## Step 5 — Install Python Dependencies

Dependencies are installed by `install.sh`. To install manually:

```bash
sudo apt install -y python3-libcamera python3-prctl libatlas-base-dev
pip3 install -r requirements.txt --break-system-packages
```

> **Note on `pykms`:** `picamera2` installed via pip imports `pykms` at module level for its DRM preview. `python3-kms++` (which provides `pykms`) is not available in Ubuntu 24.04 repos. Since we use `cv2.imshow` for display (not DRM), `person_detection.py` includes a lightweight stub that satisfies the import without any functional impact.

---

## Step 6 — Run Detection

```bash
python3 person_detection.py
```

The window title shows: **YOLO11 - Person Detection [RPi5 + Ubuntu]**

- The live feed runs at **1280×720** grayscale
- YOLO11n detects persons and draws bounding boxes
- Live **FPS counter** is overlaid top-left
- Press **`q`** to quit

---

## Configuration

All tunable parameters are at the top of `person_detection.py`:

```python
CAPTURE_W  = 1280   # Camera width  — increase to 1920 for higher res
CAPTURE_H  = 720    # Camera height
YOLO_IMGSZ = 320    # YOLO input size — try 416 for more accuracy
CONFIDENCE = 0.35   # Detection threshold — raise to reduce false positives
TARGET_FPS = 30     # Camera frame rate
```

| Parameter | Lower value | Higher value |
|-----------|------------|-------------|
| `YOLO_IMGSZ` | Faster, less accurate | Slower, more accurate |
| `CONFIDENCE` | More detections (more false positives) | Fewer detections (fewer false positives) |
| `CAPTURE_W/H` | Less memory, faster display | Sharper image |

---

## Troubleshooting

### `cam -l` shows no cameras

```
Available cameras:
(empty)
```

**Causes & fixes:**

| Cause | Fix |
|-------|-----|
| Ribbon cable not seated | Power OFF, reseat cable, gold contacts toward Ethernet |
| Wrong cable | Pi 5 needs 22-pin cable — Pi 4's 15-pin cable won't work |
| `camera_auto_detect=0` in config.txt | Ensure `/boot/firmware/config.txt` has `camera_auto_detect=1` |
| Old libcamera | Verify `cam -l` shows `libcamera v0.7.1` — re-run `install.sh` if not |

---

### `dmesg` shows `imx708: failed to read chip id, error -5`

Error `-5` is `EIO` (I/O error) — the kernel driver found the IMX708 in the device tree but couldn't communicate with it over I2C. This is **always a physical cable issue**.

Fix: Power off completely, reseat cable.

---

### `ModuleNotFoundError: No module named 'pykms'`

Only appears if you import `picamera2` without the stub at the top of the script. The stub in `person_detection.py` handles this automatically.

If running your own scripts, add this before importing picamera2:

```python
import sys, types

class _Stub:
    def __getattr__(self, n): return _Stub()
    def __call__(self, *a, **k): return _Stub()
    def __iter__(self): return iter([])
    def __int__(self): return 0

def _make_kms(name):
    m = types.ModuleType(name)
    for a in ["PixelFormat","PixelFormats","Card","Connector","Crtc",
              "Encoder","Plane","Framebuffer","AtomicReq","DumbFramebuffer","DrmObject"]:
        setattr(m, a, _Stub)
    return m

sys.modules["pykms"] = _make_kms("pykms")
sys.modules["kms"]   = _make_kms("kms")
```

---

### `dpkg: error: trying to overwrite '/usr/bin/cam'`

Ubuntu 24.04 ships `libcamera-tools 0.2.0` which owns `/usr/bin/cam`. The PPA's `libcamera-rpi` also ships `/usr/bin/cam`. Standard `apt install` blocks this.

Fix (run by `install.sh` automatically):

```bash
sudo dpkg -i --force-overwrite /var/cache/apt/archives/libcamera-rpi_*.deb
sudo apt --fix-broken install -y
```

---

### Low FPS (< 5)

Check if another process is using the camera:

```bash
fuser /dev/video* 2>/dev/null
```

Also try reducing `YOLO_IMGSZ` to `288` or increasing `CONFIDENCE` to `0.5`.

---

## How It Works

```
┌─────────────────────────────────────────────────────────────┐
│                    Architecture                              │
│                                                             │
│  IMX708 Sensor                                              │
│      │ (raw Bayer data)                                     │
│      ▼                                                      │
│  RP1 PiSP ISP  ──── Hardware image processing               │
│      │ (BGR888 @ 1280×720)                                  │
│      ▼                                                      │
│  CameraThread  ──── Background daemon thread                │
│      │               continuously captures latest frame     │
│      ▼                                                      │
│  Main Loop reads latest frame (non-blocking)                │
│      │                                                      │
│      ├─► YOLO11n inference @ 320×320 ──► bounding boxes    │
│      │                                                      │
│      ├─► results[0].plot() ──► annotated BGR frame          │
│      │                                                      │
│      ├─► cv2.cvtColor(BGR→GRAY) ──► grayscale display       │
│      │                                                      │
│      └─► cv2.imshow() ──► display window                    │
└─────────────────────────────────────────────────────────────┘
```

**Key design decisions:**

| Decision | Reason |
|----------|--------|
| `BGR888` format from picamera2 | OpenCV and YOLO both use BGR natively — no conversion needed |
| `create_video_configuration()` | Better ISP tuning (AE, sharpness) vs preview config |
| Threaded capture | Camera capture never blocks on YOLO inference → smooth display |
| `YOLO_IMGSZ=320` | YOLO resizes internally — capture stays full-res, inference stays fast |
| Grayscale display | Bypasses AWB calibration issue on `imx708_wide`; sufficient for detection |
| pykms stub | `python3-kms++` unavailable on Ubuntu Noble; DRM preview not needed |

---

## Project Structure

```
rpi5_ubuntu_camera/
├── README.md                  # This file
├── requirements.txt           # Python package dependencies
├── .gitignore                 # Ignores model weights, images, cache
├── person_detection.py        # Main detection script
└── scripts/
    ├── install.sh             # Full automated setup (run with sudo)
    └── validate.sh            # Post-reboot hardware validation
```

---

## License

This project — all scripts, documentation, and code in this repository — is released under the **MIT License**. See [LICENSE](LICENSE) for the full text.

You are free to use, modify, and distribute this project for personal or commercial purposes.

---

## Acknowledgements

This project depends on the following open-source libraries:

| Library | Author | License |
|---------|--------|---------|
| [libcamera](https://github.com/raspberrypi/libcamera) | Raspberry Pi Ltd & libcamera community | LGPL-2.1 |
| [libpisp](https://github.com/raspberrypi/libpisp) | Raspberry Pi Ltd | BSD-2-Clause |
| [rpicam-apps](https://github.com/raspberrypi/rpicam-apps) | Raspberry Pi Ltd | BSD-2-Clause |
| [picamera2](https://github.com/raspberrypi/picamera2) | Raspberry Pi Ltd | BSD-2-Clause |
| [ultralytics](https://github.com/ultralytics/ultralytics) | Ultralytics | AGPL-3.0 |
| [OpenCV](https://github.com/opencv/opencv) | OpenCV team | Apache-2.0 |

The precompiled Ubuntu packages for `libcamera-rpi`, `libpisp-rpi`, and `rpicam-apps-rpi` are provided by the [ppa:manajev/pi5-camera](https://launchpad.net/~manajev/+archive/ubuntu/pi5-camera) PPA — an unofficial repackaging maintained by the community.
