#!/usr/bin/env bash
set -euo pipefail

# Tạo kho Sileo (APT Repo) sẵn sàng host lên GitHub Pages từ thư mục dist/*.deb

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
REPO_DIR="$ROOT_DIR/sileo-repo"
IOS_VER="${HOBANG_IOS_VERSION:-1.5.0}"

mkdir -p "$REPO_DIR/debs" "$REPO_DIR/depictions"

if ! ls "$DIST_DIR"/*.deb >/dev/null 2>&1; then
  echo "[!] Không tìm thấy file .deb trong $DIST_DIR. Hãy chạy scripts/build_all.sh trước."
  exit 1
fi

cp "$DIST_DIR"/*.deb "$REPO_DIR/debs/"

cd "$REPO_DIR"
dpkg-scanpackages -m ./debs > Packages
bzip2 -fks Packages
gzip -fk Packages

cat > Release <<EOF
Origin: HoBang CarPlay Repo
Label: HoBang CarPlay
Suite: stable
Version: ${IOS_VER}
Codename: ios
Architectures: iphoneos-arm iphoneos-arm64
Components: main
Description: Kho Sileo chính thức cho HoBang CarPlay Split-Screen (Tự động cập nhật từ GitHub)
EOF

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
          "markdown": "- Hỗ trợ cả Rootless (iOS 15-18) và Rootful (iOS 13-14).\\n- Tự động biên dịch & phát hành liên tục qua GitHub Actions."
        }
      ]
    }
  ],
  "class": "DepictionTabView"
}
EOF

echo "[OK] Đã tạo Sileo Repo v${IOS_VER} tại: $REPO_DIR"
