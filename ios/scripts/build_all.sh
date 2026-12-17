#!/usr/bin/env bash
set -euo pipefail

# Build cả 2 bản .deb cho Sileo:
# 1) Rootless (iphoneos-arm64) -> iOS 15 - 18 (Dopamine, palera1n rootless)
# 2) Rootful  (iphoneos-arm)   -> iOS 13 - 14 (checkra1n, unc0ver, Taurine, Odyssey)

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
mkdir -p "$DIST_DIR"

if [ -z "${THEOS:-}" ]; then
  echo "[!] Biến môi trường THEOS chưa được thiết lập (vd: export THEOS=~/theos)"
  exit 1
fi

cd "$ROOT_DIR"

# Tự động cập nhật số phiên bản khi chạy CI/CD để Sileo luôn báo có bản cập nhật mới
if [ -n "${HOBANG_IOS_VERSION:-}" ]; then
  echo "[*] Đặt phiên bản build: $HOBANG_IOS_VERSION"
  sed -i.bak "s/^Version:.*/Version: ${HOBANG_IOS_VERSION}/" control
  rm -f control.bak
fi

echo "=========================================="
echo "[1/2] Biên dịch HoBang-iOS bản ROOTLESS (iOS 15-18)..."
echo "=========================================="
rm -rf packages .theos
make clean >/dev/null 2>&1 || true
make package THEOS_PACKAGE_SCHEME=rootless FINALPACKAGE=1
cp packages/*.deb "$DIST_DIR/HoBang_iOS_Rootless_Sileo.deb"

echo "=========================================="
echo "[2/2] Biên dịch HoBang-iOS bản ROOTFUL (iOS 13-14)..."
echo "=========================================="
rm -rf packages .theos
make clean >/dev/null 2>&1 || true
make package FINALPACKAGE=1
cp packages/*.deb "$DIST_DIR/HoBang_iOS_Rootful_Sileo.deb"

echo "=========================================="
echo "[OK] Đã xuất 2 file .deb cho Sileo tại: $DIST_DIR"
ls -lh "$DIST_DIR"/*.deb
