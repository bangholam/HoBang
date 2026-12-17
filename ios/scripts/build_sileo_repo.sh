#!/usr/bin/env bash
set -euo pipefail

# Tạo kho Sileo chuẩn APT (đủ SHA256/MD5Sum trong Release + Packages.gz/bz2/xz/zst)

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
REPO_DIR="$ROOT_DIR/sileo-repo"
IOS_VER="${HOBANG_IOS_VERSION:-1.5.0}"

rm -rf "$REPO_DIR"
mkdir -p "$REPO_DIR/debs" "$REPO_DIR/depictions"

if ! ls "$DIST_DIR"/*.deb >/dev/null 2>&1; then
  echo "[!] Không tìm thấy file .deb trong $DIST_DIR. Hãy chạy scripts/build_all.sh trước."
  exit 1
fi

cp "$DIST_DIR"/*.deb "$REPO_DIR/debs/"

cd "$REPO_DIR"
dpkg-scanpackages -m debs > Packages
gzip -9kc Packages > Packages.gz
bzip2 -9kc Packages > Packages.bz2
xz -9kc Packages > Packages.xz
if command -v zstd >/dev/null 2>&1; then
  zstd -19 -k -f Packages -o Packages.zst
fi

# Tạo file Release chuẩn APT có đầy đủ MD5Sum, SHA1, SHA256, SHA512 cho Sileo 2.x
apt-ftparchive \
  -o APT::FTPArchive::Release::Origin="HoBang CarPlay" \
  -o APT::FTPArchive::Release::Label="HoBang CarPlay" \
  -o APT::FTPArchive::Release::Suite="stable" \
  -o APT::FTPArchive::Release::Version="${IOS_VER}" \
  -o APT::FTPArchive::Release::Codename="ios" \
  -o APT::FTPArchive::Release::Architectures="iphoneos-arm iphoneos-arm64 iphoneos-arm64e" \
  -o APT::FTPArchive::Release::Components="main" \
  -o APT::FTPArchive::Release::Description="HoBang CarPlay Split-Screen Official Sileo Repo" \
  release . > Release

cat > depictions/com.hobang.carplay.json <<EOF
{
  "minVersion": "0.1",
  "headerImage": "",
  "tintColor": "#2563EB",
  "tabs": [
    {
      "tabname": "Giới thiệu",
      "class": "DepictionStackView",
      "views": [
        {
          "class": "DepictionHeaderView",
          "title": "HoBang CarPlay v${IOS_VER}"
        },
        {
          "class": "DepictionMarkdownView",
          "markdown": "Ứng dụng chia màn hình CarPlay siêu nhẹ trên màn hình zin ô tô dành cho iPhone đã Jailbreak.\\n\\n- Mở mọi ứng dụng trên iPhone (YouTube, Google Maps, Vietmap, Zalo, Spotify...) lên màn hình CarPlay.\\n- 6 kiểu chia màn hình chuẩn gọn gàng + kéo tự do vách ngăn + Setup chia màn hình gần nhất (1 chạm).\\n- Màn hình khởi động **HoBang**, cụm đồng hồ tốc độ GPS, nút Siri, điều khiển nhạc, tự ghim vị trí đỗ xe.\\n- Chế độ **LITE** tự tối ưu RAM chạy mượt trên cả iPhone 6s / SE / 7 / 8 (2GB RAM).\\n- Cập nhật liên tục tự động mỗi khi chỉnh sửa mã nguồn trên GitHub."
        }
      ]
    },
    {
      "tabname": "Phiên bản",
      "class": "DepictionStackView",
      "views": [
        {
          "class": "DepictionSubheaderView",
          "title": "v${IOS_VER}"
        },
        {
          "class": "DepictionMarkdownView",
          "markdown": "- Hỗ trợ Rootless (iOS 15-18), Rootful (iOS 13-14) và RootHide.\\n- Tự động biên dịch & phát hành liên tục qua GitHub Actions."
        }
      ]
    }
  ],
  "class": "DepictionTabView"
}
EOF

echo "[OK] Đã tạo Sileo Repo chuẩn APT v${IOS_VER}:"
cat Release
