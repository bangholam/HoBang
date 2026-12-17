# HoBang — CarPlay (iOS Jailbreak) & Android Auto Split-Screen

**HoBang** là bộ ứng dụng chia màn hình ô tô siêu nhẹ dành cho cả **Android (Android Auto / Màn Android)** và **iOS Jailbreak (CarPlay qua Sileo)**, hỗ trợ **tự động biên dịch & cập nhật liên tục** ngay khi bạn chỉnh sửa mã nguồn trên GitHub.

---

## Tải bản mới nhất (Luôn tự động cập nhật)

| Nền tảng | Đường dẫn tải trực tiếp (Bản mới nhất) | Cập nhật tự động |
|---|---|---|
| **Android (.apk)** *(Android 7.0 – 16 + Android Auto)* | [Tải HoBang.apk mới nhất](https://github.com/bangholam/HoBang/releases/latest/download/HoBang.apk) | Tự kiểm tra & báo cập nhật ngay trong app (**Cài đặt → Kiểm tra bản cập nhật mới nhất**) |
| **iOS Rootless (.deb)** *(iOS 15 – 18: Dopamine, palera1n)* | [Tải HoBang_iOS_Rootless_Sileo.deb](https://github.com/bangholam/HoBang/releases/latest/download/HoBang_iOS_Rootless_Sileo.deb) | Thêm nguồn Sileo 1 lần: `https://bangholam.github.io/HoBang/` |
| **iOS Rootful (.deb)** *(iOS 13 – 14: checkra1n, unc0ver, Taurine)* | [Tải HoBang_iOS_Rootful_Sileo.deb](https://github.com/bangholam/HoBang/releases/latest/download/HoBang_iOS_Rootful_Sileo.deb) | Thêm nguồn Sileo 1 lần: `https://bangholam.github.io/HoBang/` |
| **Trang tải nhanh & Thêm Sileo 1 chạm** | https://bangholam.github.io/HoBang/ | Mở trên Safari (iPhone) hoặc Chrome (Android) |

---

## Cấu trúc mã nguồn (Chỉnh sửa trực tiếp trên GitHub)

- [`android/`](android/) — Mã nguồn Kotlin/Gradle đầy đủ của **HoBang Android** (gồm giao diện chia 6 kiểu, Setup gần nhất, Android Auto `CarAppService`, và `UpdateChecker.kt` tự kiểm tra cập nhật OTA).
- [`ios/`](ios/) — Mã nguồn Objective-C/Theos đầy đủ của **HoBang iOS CarPlay** (gồm FrontBoard `FBScene`, `CRCarPlayAppPolicyEvaluator` hooks, và bảng cài đặt `HoBangPrefs`).
- [`.github/workflows/build-android.yml`](.github/workflows/build-android.yml) — Tự động build lại `HoBang.apk`, tăng số phiên bản, cập nhật Release `latest` và `version.json` mỗi khi bạn sửa bất kỳ file nào trong `android/`.
- [`.github/workflows/build-ios.yml`](.github/workflows/build-ios.yml) — Tự động build lại 2 file `.deb` (Rootless & Rootful), tăng số phiên bản, cập nhật Release `latest` và **Sileo APT Repo** mỗi khi bạn sửa bất kỳ file nào trong `ios/`.

---

## Cách thêm tính năng & tự động cập nhật ứng dụng

1. Mở bất kỳ file nào trong thư mục **`android/`** hoặc **`ios/`** ngay trên GitHub → bấm biểu tượng cây bút (**Edit**) để sửa code → bấm **Commit changes**.
2. GitHub Actions tự động chạy (~1–2 phút) và tự tăng phiên bản (`1.5.X`):
   - **Trên Android**: Mở app HoBang (hoặc vào *Cài đặt → Kiểm tra bản cập nhật mới nhất*) → hiện thông báo bản mới → bấm **Tải & Cập nhật ngay** để cài đè (không mất cài đặt cũ).
   - **Trên iPhone (Sileo)**: Mở Sileo → kéo xuống làm mới nguồn `https://bangholam.github.io/HoBang/` → bấm **Cập nhật (Upgrade)** → Respring!
