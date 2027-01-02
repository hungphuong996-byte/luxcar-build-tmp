# LuxCar — Bộ Ứng Dụng & Tweak CarPlay Tự Viết Sạch Cho iPhone 7 (`iOS 15.8.8`) & VinFast Lux A

Dự án được thiết kế và viết mới **100% từ đầu (clean-room)** dành cho **iPhone 7 (`iOS 15.8.8`, chip A10, RAM 2 GB, `arm64`)** kết nối Apple CarPlay trên màn hình dọc 10.4" của **VinFast Lux A2.0**.

## 1. Cấu trúc dự án

| Thư mục | Đầu ra | Cách cài trên iPhone 7 | Tính năng chính |
|---|---|---|---|
| `LuxCarApp/` | **`LuxCarApp.tipa`** | Cài vĩnh viễn qua **TrollStore** *(tắt nguồn không mất)* | Chia đôi màn dọc trên/dưới cho Lux A (`50/50`, `65/35`, Full); YouTube (lọc quảng cáo nhẹ) / Web; IPTV `.m3u8` (`AVPlayer` giải mã phần cứng); Bản đồ `MapKit` nhẹ RAM + tốc độ GPS; Trợ lý giọng nói tiếng Việt (`vi-VN`) kết nối **Siri vô-lăng** + **Gemini AI** |
| `LuxCarHUD/` | **`LuxCarHUD.deb`** *(Rootless `iphoneos-arm64`)* | Cài qua **Sileo / Filza** trên **Dopamine** | **Bong bóng tốc độ GPS nổi** trên màn hình CarPlay (chạm đổi giới hạn `50–120 km/h`, kéo thả vị trí, viền đỏ nhấp nháy + kêu cảnh báo khi quá tốc độ); **Âm thanh chào** khi cắm/rút CarPlay; mục cài đặt trực tiếp trong **Cài đặt iOS → LuxCar HUD** |
| `.github/workflows/build.yml` | Tự động build trên **GitHub Actions (macOS)** | Không cần máy Mac | Tự chạy Unit Tests + biên dịch song song cả `LuxCarApp.tipa` và `LuxCarHUD.deb` |

---

## 2. Cách biên dịch thành file `.tipa` và `.deb` từ máy tính Windows (miễn phí 100%)

1. Tạo một kho lưu trữ mới trên **GitHub** (có thể đặt chế độ **Private** để dùng cá nhân), ví dụ `luxcar-ios`.
2. Mở PowerShell trong thư mục `LuxCar` này và đẩy code lên GitHub:
   ```powershell
   git init
   git add .
   git commit -m "Initial LuxCar clean-room build"
   git branch -M main
   git remote add origin https://github.com/<ten-tai-khoan>/luxcar-ios.git
   git push -u origin main
   ```
3. Mở tab **Actions** trên GitHub → chọn workflow **Build LuxCar (App .tipa & Tweak .deb)** → chờ khoảng 3–5 phút để hoàn thành cả 2 job (`build-app` và `build-tweak`).
4. Kéo xuống mục **Artifacts**, tải về 2 file:
   - `LuxCarApp-tipa` → giải nén lấy **`LuxCarApp.tipa`**.
   - `LuxCarHUD-rootless-deb` → giải nén lấy **`com.luxcar.hud_1.0.0_iphoneos-arm64.deb`**.

---

## 3. Cài đặt lên iPhone 7 (`iOS 15.8.8`) khi nhận được máy

### Bước 1: Cài `TrollStore` + `Dopamine` (làm 1 lần duy nhất từ Windows)
1. Trên iPhone 7: tạm tắt **Tìm iPhone (Find My)**, đảm bảo máy có sẵn app hệ thống **Mẹo (Tips)**.
2. Tải bản mới nhất của **TrollRestore** (`github.com/JJTech0130/TrollRestore`) chạy trên Windows để cài **TrollStore** vào app Mẹo → khởi động lại máy → mở Mẹo bấm **Install TrollStore**.
3. Tải **`Dopamine.tipa`** (`github.com/opa334/Dopamine`) → mở bằng **TrollStore** → bấm **Jailbreak** để có **Sileo** *(sau này hết pin bật lại chỉ cần mở Dopamine bấm 1 nút, không cần máy tính)*.

### Bước 2: Cài `LuxCarApp.tipa` & `LuxCarHUD.deb`
1. Chép **`LuxCarApp.tipa`** sang iPhone 7 → chia sẻ mở bằng **TrollStore** → cài xong mở app trên iPhone để cấp quyền **Vị trí (GPS)**, **Micro**, **Nhận diện giọng nói** và (tùy chọn) dán **Gemini API Key** + link **IPTV `.m3u`**.
2. Chép **`com.luxcar.hud_1.0.0_iphoneos-arm64.deb`** sang iPhone 7 → mở bằng **Sileo** (hoặc Filza) để cài → **Respring**.
3. *(Tùy chọn âm chào riêng)*: Chép file âm thanh `welcome.m4a`, `goodbye.m4a`, `overspeed.m4a` vào đường dẫn `/var/jb/var/mobile/Documents/LuxCar/`.

---

## 4. Ghi chú xử lý lỗi thực tế khi nhận iPhone 7
- Nếu khi cắm lên xe VinFast Lux A gặp bất kỳ lỗi hiển thị, lệch tọa độ bong bóng, hay crash log (`CrashReporter` / `Settings → Privacy → Analytics`), chỉ cần gửi log vào cuộc trò chuyện để chỉnh trực tiếp rồi đẩy GitHub Actions build bản sửa trong 3 phút.
- *Lưu ý an toàn giao thông:* Chỉ sử dụng các tính năng xem video (YouTube/IPTV) khi xe đang đỗ hoặc phục vụ hành khách ghế phụ.
