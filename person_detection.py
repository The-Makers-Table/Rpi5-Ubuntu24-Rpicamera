# pyrefly: ignore [missing-import]
import sys
import types
import threading
import time

# ── pykms/kms stub ────────────────────────────────────────────────────────────
# picamera2 imports DrmPreview at module level which requires pykms.
# We use cv2.imshow for display so DrmPreview is never called.
# This stub satisfies the import without any functional impact.
class _Stub:
    def __getattr__(self, name): return _Stub()
    def __call__(self, *a, **kw): return _Stub()
    def __iter__(self): return iter([])
    def __int__(self): return 0
    def __str__(self): return ""

def _make_kms_module(name):
    mod = types.ModuleType(name)
    for attr in ["PixelFormat", "PixelFormats", "Card", "Connector",
                 "Crtc", "Encoder", "Plane", "Framebuffer",
                 "AtomicReq", "DumbFramebuffer", "DrmObject"]:
        setattr(mod, attr, _Stub)
    mod.__dict__.update({k: _Stub() for k in dir(mod) if not k.startswith("_")})
    return mod

for _name in ("pykms", "kms"):
    sys.modules[_name] = _make_kms_module(_name)
# ─────────────────────────────────────────────────────────────────────────────

from ultralytics import YOLO
import cv2
from picamera2 import Picamera2
import numpy as np

# ═══════════════════════════════════════════════════════════════════════════════
#  CONFIGURATION
#  Tweak these values to balance quality vs speed for your setup.
# ═══════════════════════════════════════════════════════════════════════════════
CAPTURE_W  = 1280   # Camera capture width  — IMX708 supports up to 4608
CAPTURE_H  = 720    # Camera capture height — 720p is the Pi 5 sweet spot
YOLO_IMGSZ = 320    # YOLO inference size   — smaller = faster (try 416 for accuracy)
CONFIDENCE = 0.35   # Detection confidence threshold (0.0 – 1.0)
TARGET_FPS = 30     # Target camera frame rate
# ═══════════════════════════════════════════════════════════════════════════════


class CameraThread:
    """
    Runs Picamera2 frame capture in a background daemon thread.

    The main detection loop always reads the LATEST available frame without
    blocking on camera I/O. This decouples YOLO inference latency from the
    camera's hardware frame rate, making the display significantly smoother.

    Why BGR888?
    -----------
    OpenCV and YOLO both use BGR byte order (Blue-Green-Red) internally.
    Requesting BGR888 from picamera2 means the ISP does the conversion
    once — no extra cv2.cvtColor() call needed per frame.
    """

    def __init__(self):
        self.picam2 = Picamera2()
        cfg = self.picam2.create_video_configuration(
            main={"size": (CAPTURE_W, CAPTURE_H), "format": "BGR888"},
            controls={
                "FrameRate": TARGET_FPS,
                "Sharpness": 1.5,  # crispness helps edge detection in grayscale
                "Contrast":  1.2,  # slightly higher contrast looks better in gray
            }
        )
        self.picam2.configure(cfg)
        self._frame   = None
        self._lock    = threading.Lock()
        self._running = False

    def start(self):
        self.picam2.start()
        # Allow auto-exposure (AE) to stabilise before capturing
        print("  Waiting for AE to settle...")
        time.sleep(1)
        self._running = True
        t = threading.Thread(target=self._loop, daemon=True)
        t.start()
        return self

    def _loop(self):
        """Continuously grab frames — always keeps only the latest."""
        while self._running:
            frame = self.picam2.capture_array()
            with self._lock:
                self._frame = frame

    def read(self):
        """Return a copy of the latest frame, or None if not yet ready."""
        with self._lock:
            return self._frame.copy() if self._frame is not None else None

    def stop(self):
        self._running = False
        self.picam2.stop()


# ── Load YOLO ─────────────────────────────────────────────────────────────────
print("Loading YOLO model...")
model = YOLO("yolo11n.pt")   # Downloads ~6 MB on first run
                              # Swap to yolo11s.pt for higher accuracy
print("✅ YOLO ready.")

# ── Start Camera ──────────────────────────────────────────────────────────────
print("Starting camera...")
cam = CameraThread().start()

while cam.read() is None:
    time.sleep(0.05)
print(f"✅ Camera ready — {CAPTURE_W}×{CAPTURE_H} @ {TARGET_FPS} fps")
print("Press 'q' to quit.\n")

# ── FPS tracking ──────────────────────────────────────────────────────────────
fps_display = 0.0
frame_count  = 0
fps_timer    = time.time()

# ── Main Loop ─────────────────────────────────────────────────────────────────
while True:
    frame = cam.read()
    if frame is None:
        continue

    # Run YOLO inference on the full BGR frame.
    # YOLO resizes internally to YOLO_IMGSZ; the captured frame stays full-res.
    results = model(frame, imgsz=YOLO_IMGSZ, conf=CONFIDENCE,
                    classes=[0],   # 0 = person (COCO class) — ignore everything else
                    verbose=False)

    # Annotate the full-res frame with bounding boxes
    annotated = results[0].plot()

    # Convert to grayscale for display.
    # Grayscale sidesteps the imx708_wide AWB calibration issue and is
    # sufficient for person detection monitoring.
    # YOLO detection quality is unaffected — it received full BGR above.
    gray = cv2.cvtColor(annotated, cv2.COLOR_BGR2GRAY)

    # FPS counter
    frame_count += 1
    elapsed = time.time() - fps_timer
    if elapsed >= 1.0:
        fps_display = frame_count / elapsed
        frame_count = 0
        fps_timer   = time.time()

    # Overlay stats (white text on grayscale background)
    cv2.putText(gray, f"FPS: {fps_display:.1f}",
                (10, 35), cv2.FONT_HERSHEY_SIMPLEX, 1.1, 255, 2)
    cv2.putText(gray, f"{CAPTURE_W}x{CAPTURE_H} | YOLO@{YOLO_IMGSZ}",
                (10, 70), cv2.FONT_HERSHEY_SIMPLEX, 0.6, 200, 2)

    cv2.imshow("YOLO11 - Person Detection [RPi5 + Ubuntu]", gray)

    if cv2.waitKey(1) & 0xFF == ord("q"):
        break

# ── Cleanup ───────────────────────────────────────────────────────────────────
cam.stop()
cv2.destroyAllWindows()
print("Stopped.")
