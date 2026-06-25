#!/bin/bash
# =============================================================================
#  validate.sh — Post-reboot camera hardware validation
#  Run with: bash scripts/validate.sh
# =============================================================================

BOLD='\033[1m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; CYAN='\033[0;36m'; NC='\033[0m'
banner() { echo -e "\n${CYAN}${BOLD}=== $1 ===${NC}\n"; }
pass()   { echo -e "  ${GREEN}[PASS]${NC} $1"; }
fail()   { echo -e "  ${RED}[FAIL]${NC} $1"; }
info()   { echo -e "  ${YELLOW}[INFO]${NC} $1"; }

ISSUES=0

banner "Camera Stack Validation"

# 1. video group
echo -e "${BOLD}[1/4] video group membership${NC}"
if groups "$USER" | grep -q "\bvideo\b"; then
    pass "User '$USER' is in the video group"
else
    fail "User not in video group — run: sudo usermod -a -G video \$USER && sudo reboot"
    ISSUES=$((ISSUES+1))
fi

# 2. libcamera version
echo -e "\n${BOLD}[2/4] libcamera version${NC}"
if cam --version 2>/dev/null | grep -q "0.7"; then
    pass "libcamera-rpi 0.7.x detected (PPA version)"
elif command -v cam &>/dev/null; then
    info "cam found: $(cam --version 2>/dev/null | head -1)"
else
    fail "cam command not found — run install.sh"
    ISSUES=$((ISSUES+1))
fi

# 3. cam -l (sensor detection)
echo -e "\n${BOLD}[3/4] Camera sensor detection (cam -l)${NC}"
CAM_OUT=$(cam -l 2>&1)
echo "$CAM_OUT" | grep -v "^$" | head -10 | sed 's/^/  /'
if echo "$CAM_OUT" | grep -qi "imx708"; then
    pass "IMX708 sensor detected ✅"
else
    fail "No IMX708 found — check ribbon cable seating on CAM0/CAM1"
    ISSUES=$((ISSUES+1))
fi

# 4. Python imports
echo -e "\n${BOLD}[4/4] Python imports${NC}"
python3 - << 'EOF'
import sys, types

class _Stub:
    def __getattr__(self, n): return _Stub()
    def __call__(self, *a, **k): return _Stub()
    def __iter__(self): return iter([])
    def __int__(self): return 0

def _mod(name):
    import types as t
    m = t.ModuleType(name)
    for a in ["PixelFormat","PixelFormats","Card","Connector","Crtc",
              "Encoder","Plane","Framebuffer","AtomicReq","DumbFramebuffer","DrmObject"]:
        setattr(m, a, _Stub)
    return m

for n in ("pykms","kms"):
    sys.modules[n] = _mod(n)

errors = []
for pkg in ["picamera2", "cv2", "ultralytics", "numpy"]:
    try:
        __import__(pkg)
        print(f"  ✅ {pkg}")
    except ImportError as e:
        print(f"  ❌ {pkg} — {e}")
        errors.append(pkg)

sys.exit(1 if errors else 0)
EOF

if [ $? -ne 0 ]; then
    ISSUES=$((ISSUES+1))
fi

# Summary
banner "Result"
if [ "$ISSUES" -eq 0 ]; then
    echo -e "${GREEN}${BOLD}ALL CHECKS PASSED ✅${NC}"
    echo "  Run: python3 person_detection.py"
else
    echo -e "${RED}${BOLD}$ISSUES issue(s) found — fix above errors and re-run.${NC}"
fi
