# StemSplit — On-Device Vocal & Music Separator for iOS (TrollStore)

**StemSplit** is a lightweight, 100% on-device iOS stem separation app built with **Objective-C / UIKit + Theos**, designed for **TrollStore** (`.tipa`) and optimized to run smoothly even on older devices such as the **iPhone 7 Plus (Apple A10 Fusion, 3 GB RAM, iOS 15)**.

It integrates **two AI separation engines** in a single app so you can switch freely depending on whether you want speed or maximum vocal cleanliness:
- **Spleeter 2-Stems (Fast):** Lightweight U-Net (~25–45s per song on iPhone 7 Plus).
- **UVR-MDX-NET (`Inst_HQ_3`, Clean):** High-quality vocal/instrumental separation (~1.5–2.5 min on iPhone 7 Plus), plus support for importing custom `.onnx` MDX-Net models from Files.

---

## Features

- **100% On-Device & Offline:** Runs locally via **ONNX Runtime (C API)** and hardware-accelerated **Apple Accelerate (`vDSP_DFT_zrop`)** — no cloud servers, no subscriptions.
- **Dual Engine Selector:** Switch between **Spleeter (Fast)** and **UVR-MDX-NET (Clean)** right inside the app.
- **On-Demand Model Manager:** Keeps the `.tipa` lightweight (~15–20 MB). Download or delete models anytime inside the app, or import custom `.onnx` models from Files.
- **Low-RAM Streaming Architecture:** Processes audio in small overlapped chunks inside `@autoreleasepool` and writes directly to disk, preventing iOS Jetsam crashes on 3 GB RAM devices.
- **Real-Time Dual-Track Mixer:** Phase-locked `AVAudioEngine` playback with instant **0%–100% Vocal** and **0%–100% Instrumental** sliders, plus quick presets (*Original*, *Karaoke*, *Vocal Only*).
- **Mix Export:** Export your custom vocal/music balance directly to **`.m4a` (AAC 256 kbps)** or **`.wav` (16-bit lossless)** and save/share via Files.

## Installation (TrollStore)

1. Download the latest **`StemSplit.tipa`** from the **GitHub Actions** artifacts (or Releases).
2. Open **`StemSplit.tipa`** with **TrollStore** to install permanently (iOS 15.0+, `arm64`).
3. Open **StemSplit** -> tap **Models** (top-right) -> download **Spleeter** and/or **MDX-Net**.
4. Pick any audio file (`.mp3`, `.m4a`, `.wav`, `.flac`) from **Files**, tap **Separate Vocal & Music**, adjust the sliders, and export!

## Building

This project builds automatically on **`ubuntu-22.04`** via GitHub Actions (`.github/workflows/build.yml`) using **Theos + Linux iOS Toolchain** and prebuilt **`onnxruntime-ios-static-xcframework`**.

---

# Tiếng Việt (Phụ lục)

**StemSplit** là ứng dụng tách **Vocal (giọng hát)** và **Nhạc nền (Instrumental)** chạy **100% trực tiếp trên iPhone** (không cần máy chủ), viết bằng **Objective-C / UIKit (Theos)** để cài đặt qua **TrollStore (`.tipa`)** và được tối ưu riêng cho **iPhone 7 Plus (chip A10, RAM 3 GB, iOS 15)**.

### Tính năng chính
- **Gộp 2 engine AI trong cùng 1 app:**
  - **Spleeter 2-Stems (Nhanh):** Tách nhanh (~25–45 giây/bài trên iPhone 7 Plus), nhẹ RAM.
  - **UVR-MDX-NET (Sạch):** Tách giọng hát rất sạch (~1.5–2.5 phút/bài trên iPhone 7 Plus), hỗ trợ nhập thêm file `.onnx` tùy chỉnh từ Tệp (Files).
- **Tải model linh hoạt trong app:** File `.tipa` siêu nhẹ; mở app vào mục **Models** bấm tải 1 chạm hoặc xóa bất cứ lúc nào để tiết kiệm dung lượng.
- **Chỉnh `% Vocal` và `% Nhạc` theo thời gian thực:** Kéo thanh trượt 0% – 100% mượt tức thì không độ trễ, có sẵn nút nhanh *Original*, *Karaoke (0/100)*, *Vocal Only*.
- **Xuất file (Export):** Xuất bản mix theo tỷ lệ `%` đã chỉnh ra **`.m4a` (AAC 256 kbps)** hoặc **`.wav`** để lưu vào Tệp / chia sẻ.

### Hướng dẫn cài đặt
1. Tải file **`StemSplit.tipa`** từ mục **GitHub Actions** (Artifacts).
2. Mở bằng **TrollStore** để cài lên máy (hỗ trợ iOS 15.0+, `arm64`).
3. Mở app -> bấm **Models** ở góc trên phải -> tải **Spleeter** và/hoặc **MDX-Net**.
4. Chọn file nhạc từ ứng dụng **Tệp (Files)** -> bấm **Separate Vocal & Music** -> kéo thanh `% Vocal` / `% Nhạc` và bấm **Export** nếu muốn lưu lại.
