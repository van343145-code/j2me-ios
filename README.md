# NSOVTIDOL QLTK iOS (.ipa) — Đợt 1

Dự án All-in-One đa tài khoản (**2 Tab: Tài khoản & Chức năng Auto + Cửa sổ xem Game ảnh thật + Rust Multi-Instance Core + Địa hình va chạm thật từ `Class_cs` + Protocol TCP `188/217/251`**).

## Cấu trúc thư mục
- `core/` — Lõi Rust đa phiên (`protocol.rs`, `terrain.rs`, `manager.rs`, `ffi.rs`, `server.rs`, `main.rs`) không phụ thuộc crate ngoài.
- `assets/` — Ảnh PNG (tilemap `t1..t5`, nền parallax, `Big0/3/4`, `del/5,9`, HUD `x1/hd/`) và toàn bộ 161 file `map/*` trích xuất từ `NSOVTIDOL.jar`.
- `ios/` — Ứng dụng SwiftUI iOS 15+ (`2 Tab`, `GameWindowView`, `CoreBridge`, `project.yml` cho XcodeGen, kèm `Resources/nso_assets`).
- `.github/workflows/build-ipa.yml` — Workflow GitHub Actions (`macos-latest`) tự biên dịch `libnso_core.a` (ARM64) và đóng gói file **`NSOVTIDOL-QLTK-unsigned.ipa`**.

## 1. Chạy & test ngay trên Windows / iPhone LAN
Chạy `run-windows.bat` (hoặc `core\target\release\nso-qltk.exe`):
- Mở trình duyệt tại `http://127.0.0.1:8787` (hoặc mở trên **Safari của iPhone** qua `http://<IP-PC>:8787` cùng Wi-Fi).
- Gõ trực tiếp lệnh CMD trên cửa sổ console (`help`, `st`, `sel 1-5`, `sync 75 55 22 7`, `view 1`, `hide`, `connect 1 host:port user pass 251`).

## 2. Xuất file `.ipa` cài thẳng lên iPhone (TrollStore / Sideloadly / AltStore)
Vì Windows không có Apple Xcode SDK để biên dịch nhị phân iOS ARM64 cục bộ, chỉ cần đẩy thư mục này lên 1 repo GitHub của bạn:

```bash
cd c:\Users\Admin\Documents\Codex\NSOVTIDOL-iOS
git init -b main
git add .
git commit -m "NSOVTIDOL QLTK iOS Phase 1"
git remote add origin https://github.com/<USER>/<REPO>.git
git push -u origin main
```

Sau ~3 phút, vào tab **Actions -> Build iOS IPA (NSOVTIDOL QLTK) -> Artifacts** tải về **`NSOVTIDOL-QLTK-unsigned.ipa`** và cài lên iPhone bằng **TrollStore / Sideloadly / AltStore**.
