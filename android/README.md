# HoBang v1.5 — Ứng dụng Chia Màn Hình Car Cockpit Siêu Nhẹ (Android & Android Auto)

**HoBang** là ứng dụng chia màn hình xe hơi siêu nhẹ (Android 7.0+, tối ưu cả máy yếu RAM 1.5–2GB), hỗ trợ:
- Chạy trực tiếp trên **điện thoại Android / màn hình Android ô tô / Android Box** (Car Home Launcher).
- Tích hợp sẵn **mô-đun Android Auto (`CarAppService` + `SurfaceCallback` + `VirtualDisplay`)** để hiển thị trên **màn hình zin của xe qua Android Auto**.

---

## Tính năng nổi bật

- **Màn hình chào "HoBang"** sang trọng (logo + hiệu ứng quét sáng + thanh tải mảnh) xuất hiện trước khi vào giao diện chính (trên cả điện thoại lẫn màn hình zin Android Auto).
- **6 kiểu chia màn hình gọn gàng + Setup chia màn hình gần nhất**:
  - `Toàn màn hình (1 App)`, `Chia đôi (Ngang)`, `Chia trên/dưới (Dọc)`, `3 App (1 Trái + 2 Phải)`, `3 App (1 Trên + 2 Dưới)`, `Chia 4 ô (2x2)`.
  - Tự động lưu tối đa **4 setup chia màn hình gần nhất** (gồm kiểu chia + tỷ lệ `%` + đúng các app trong từng ô) để khôi phục 1 chạm.
- **Trải nghiệm lái xe rảnh tay**:
  - Cử chỉ không cần nhìn: vuốt mép trái chỉnh **Độ sáng**, vuốt mép phải chỉnh **Âm lượng**, vuốt 2 ngón đổi bài nhạc.
  - **Nút Micro** gọi trợ lý giọng nói 1 chạm, **Nút DND** chặn thông báo rác, **Khóa bố cục**, **Thanh bài đang phát (Now Playing)**, **Taplo tốc độ GPS (km/h)**, **Tự lưu vị trí đỗ xe (Auto Parking Pin)**, **Đồng hồ chuyến đi**, **Tự mở khi nổ máy xe & Ngủ sâu tiết kiệm pin**.
- **Siêu nhẹ cho máy yếu (LITE Mode)**:
  - Tự bật trên máy RAM ≤ 2.5GB: tắt animation, giới hạn 2 ô, có **Watchdog** bảo vệ ô Bản đồ (Ô 1) và **cảnh báo quá nhiệt taplo (> 43°C)**.

---

## Bước 1: Xuất file `.apk` cài đặt

### Cách 1: Xuất tự động bằng GitHub Actions (Không cần cài Android Studio)
1. Tạo 1 repository mới trên GitHub và đẩy toàn bộ thư mục `HoBang` lên.
2. Vào tab **Actions** → chạy workflow **Build HoBang APK (Android)**.
3. Chờ ~2 phút rồi tải gói **HoBang-Android-APK** về, giải nén lấy file `app-release.apk` (đổi tên thành `HoBang.apk` cho gọn).

### Cách 2: Xuất bằng Android Studio trên máy tính
1. Mở **Android Studio** → **Open** → chọn thư mục `HoBang`.
2. Chọn menu **Build → Build Bundle(s) / APK(s) → Build APK(s)**.
3. Lấy file `.apk` tại `app/build/outputs/apk/debug/app-debug.apk`.

---

## Bước 2: Cài đặt lên điện thoại để dùng trên màn hình zin qua Android Auto

### 1. Mở chế độ Nhà phát triển trong Android Auto (bắt buộc)
1. Trên điện thoại, vào **Cài đặt → Ứng dụng → Android Auto → Cài đặt bổ sung trong ứng dụng** (hoặc tìm "Android Auto" trong Cài đặt).
2. Kéo xuống cuối cùng, chạm liên tiếp **7–10 lần** vào mục **Phiên bản (Version)** → nhấn **OK** để bật Chế độ nhà phát triển.
3. Nhấn dấu **3 chấm (⋮)** ở góc phải trên → chọn **Cài đặt cho nhà phát triển (Developer settings)** → tích chọn **Nguồn không xác định (Unknown sources)**.

### 2. Cài file `HoBang.apk` để hiện biểu tượng trên Android Auto
Do Google chặn file `.apk` bấm cài trực tiếp thông thường hiện trên Android Auto, hãy cài theo 1 trong 2 cách sau:

- **Cách A — Máy Android 10–13 (Không cần Root, dùng máy tính qua cáp USB)**:
  Bật *Gỡ lỗi USB (USB Debugging)* trên điện thoại, cắm vào máy tính và chạy lệnh:
  ```bash
  adb install -i "com.android.vending" -r HoBang.apk
  ```
- **Cách B — Máy Android 14–15**:
  - **Không Root**: Cài ứng dụng **Shizuku** (bật qua Gỡ lỗi không dây) + **KingInstaller**, sau đó mở **KingInstaller** chọn file `HoBang.apk` để cài (giả lập nguồn cài từ CH Play).
  - **Đã Root (Magisk / KernelSU)**: Cài **LSPosed** + **KingInstaller** để cài `HoBang.apk` — hoạt động ổn định nhất trên mọi bản Android Auto mới.

### 3. Mở trên xe
1. Mở ứng dụng **HoBang** trên điện thoại trước 1 lần → cấp quyền vị trí (GPS) và chọn sẵn các ứng dụng bạn muốn dùng.
2. Cắm điện thoại vào cổng USB Android Auto trên màn hình zin của xe → mở biểu tượng **HoBang** trên màn hình xe và sử dụng!
