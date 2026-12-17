#!/usr/bin/env bash
set -euo pipefail

# Build các bản .deb cho Sileo:
# 1) Rootless (iphoneos-arm64, TARGET 15.0, arm64e New ABI 0x80000002 giống hệt libellekit.dylib) -> iOS 15 - 18 (Dopamine, palera1n)
# 2) Rootful  (iphoneos-arm,   TARGET 13.0)                                                       -> iOS 13 - 14 (checkra1n, unc0ver, Taurine)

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

LDID_BIN="$(command -v ldid || find "$THEOS" -name ldid -type f -executable 2>/dev/null | head -n 1 || true)"
echo "[*] Using ldid: ${LDID_BIN:-NOT FOUND}"

echo "=========================================="
echo "[1/2] Biên dịch HoBang-iOS bản ROOTLESS (iOS 15-18, arm64e 0x80000002)..."
echo "=========================================="
rm -rf packages .theos prefs/.theos
make clean >/dev/null 2>&1 || true
make package THEOS_PACKAGE_SCHEME=rootless FINALPACKAGE=1

# Gắn chuẩn CPU_SUBTYPE_PTRAUTH_ABI (0x80000002) cho slice arm64e + ký lại ldid -S (khớp 100% với libellekit.dylib trên Dopamine iOS 16!)
RAW_RL_DEB="$(ls packages/*.deb | head -n 1)"
STAGE_RL="$(mktemp -d)"
dpkg-deb -R "$RAW_RL_DEB" "$STAGE_RL"

python3 - "$STAGE_RL" <<'PYEOF'
import os, struct, sys

stage = sys.argv[1]
targets = [
    os.path.join(stage, "var/jb/Library/MobileSubstrate/DynamicLibraries/HoBang.dylib"),
    os.path.join(stage, "var/jb/Library/PreferenceBundles/HoBangPrefs.bundle/HoBangPrefs"),
]

for path in targets:
    if not os.path.isfile(path):
        raise RuntimeError(f"Missing binary: {path}")
    data = bytearray(open(path, "rb").read())
    magic, nfat = struct.unpack(">II", data[:8])
    if magic != 0xCAFEBABE:
        raise RuntimeError(f"Not FAT Mach-O: {path}")
    patched = 0
    for i in range(nfat):
        base = 8 + i * 20
        ct, cs, off, sz, align = struct.unpack(">IIIII", data[base:base+20])
        if ct == 0x0100000C and (cs & 0x00FFFFFF) == 0x00000002:
            new_cs = 0x80000002
            struct.pack_into(">I", data, base + 4, new_cs)
            struct.pack_into("<I", data, off + 8, new_cs)
            patched += 1
            print(f"[PATCH] {os.path.basename(path)} SLICE[{i}]: 0x{cs:08x} -> 0x{new_cs:08x}")
    if patched == 0:
        raise RuntimeError(f"No arm64e slice found in {path}")
    with open(path, "wb") as f:
        f.write(data)
PYEOF

if [ -z "$LDID_BIN" ]; then
  echo "[!] Không tìm thấy ldid để ký lại binary sau khi patch 0x80000002!"
  exit 1
fi

"$LDID_BIN" -S "$STAGE_RL/var/jb/Library/MobileSubstrate/DynamicLibraries/HoBang.dylib"
"$LDID_BIN" -S "$STAGE_RL/var/jb/Library/PreferenceBundles/HoBangPrefs.bundle/HoBangPrefs"

dpkg-deb -Zlzma -b "$STAGE_RL" "$DIST_DIR/HoBang_iOS_Rootless_Sileo.deb"
rm -rf "$STAGE_RL"

echo "[*] Kiểm tra nội dung gói Rootless (.deb):"
dpkg-deb -c "$DIST_DIR/HoBang_iOS_Rootless_Sileo.deb"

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
