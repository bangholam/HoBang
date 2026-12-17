#!/usr/bin/env bash
set -euo pipefail

# Build các bản .deb chuẩn Apple Xcode cho Sileo:
# 1) Rootless (iphoneos-arm64, TARGET 15.0, arm64e New PAC ABI 0x80000002) -> iOS 15 - 18 (Dopamine, palera1n)
# 2) Rootful  (iphoneos-arm,   TARGET 13.0)                                -> iOS 13 - 14 (checkra1n, unc0ver, Taurine)

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
mkdir -p "$DIST_DIR"

if [ -z "${THEOS:-}" ]; then
  echo "[!] Biến môi trường THEOS chưa được thiết lập (vd: export THEOS=~/theos)"
  exit 1
fi

cd "$ROOT_DIR"

if [ -n "${HOBANG_IOS_VERSION:-}" ]; then
  echo "[*] Đặt phiên bản build: $HOBANG_IOS_VERSION"
  sed -i.bak "s/^Version:.*/Version: ${HOBANG_IOS_VERSION}/" control
  rm -f control.bak
fi

echo "=========================================="
echo "[1/2] Biên dịch HoBang-iOS bản ROOTLESS (iOS 15-18, New arm64e ABI)..."
echo "=========================================="
rm -rf packages .theos prefs/.theos
make clean >/dev/null 2>&1 || true
make package THEOS_PACKAGE_SCHEME=rootless FINALPACKAGE=1
cp packages/*.deb "$DIST_DIR/HoBang_iOS_Rootless_Sileo.deb"

echo "[*] Kiểm tra nội dung gói Rootless (.deb):"
dpkg-deb -c "$DIST_DIR/HoBang_iOS_Rootless_Sileo.deb"

if command -v otool >/dev/null 2>&1; then
  echo "[*] Kiểm tra Mach-O arm64e New PAC ABI (phải có caps=0x80 / PTRAUTH):"
  otool -hv .theos/obj/HoBang.dylib || true
  otool -hv prefs/.theos/obj/HoBangPrefs.bundle/HoBangPrefs || true
fi

echo "=========================================="
echo "[2/2] Biên dịch HoBang-iOS bản ROOTFUL (iOS 13-14)..."
echo "=========================================="
rm -rf packages .theos prefs/.theos
make clean >/dev/null 2>&1 || true
make package FINALPACKAGE=1
cp packages/*.deb "$DIST_DIR/HoBang_iOS_Rootful_Sileo.deb"

echo "[*] Kiểm tra nội dung gói Rootful (.deb):"
dpkg-deb -c "$DIST_DIR/HoBang_iOS_Rootful_Sileo.deb"

echo "=========================================="
echo "[OK] Đã xuất 2 file .deb cho Sileo tại: $DIST_DIR"
ls -lh "$DIST_DIR"/*.deb
