# SmoothWheel

Cuộn mượt cho chuột rời trên macOS và Windows — *smooth scrolling for non-Apple mice on macOS and Windows.*

<img src="Icon/preview.png" alt="SmoothWheel" width="128">

macOS làm mượt con lăn của Magic Mouse và trackpad, nhưng chuột rời thì vẫn nhảy từng nấc cứng. SmoothWheel chặn từng nấc con lăn bằng một event tap, nuốt nó đi, rồi phát lại thành một chuỗi event cuộn theo pixel với hiệu ứng chậm dần (ease-out). Kèm theo là vài cử chỉ chuột hay dùng.

*macOS smooths the wheel on a Magic Mouse or trackpad, but a regular mouse still jumps a notch at a time. SmoothWheel intercepts each discrete notch with a CGEventTap, swallows it, and replays it as a stream of pixel-precise scroll events with an ease-out glide — plus a few mouse gestures on top.*

## Tính năng / Features

| | |
|---|---|
| **Cuộn mượt** / Smooth scrolling | Tốc độ và độ mượt chỉnh riêng cho cuộn dọc và cuộn ngang |
| **Tăng tốc** / Acceleration | Lăn nhanh liên tiếp thì mỗi nấc đi xa hơn, tối đa ×6 |
| **Đảo chiều cuộn** / Reverse scrolling | Chỉ áp dụng cho chuột, trackpad giữ nguyên |
| **Shift + lăn** | Thành cuộn ngang |
| **Ctrl + lăn ngang** | Chuyển desktop sang trái / phải (Windows: desktop ảo) |
| **Ctrl + nút sườn chuột** | Nút 4 = Mission Control, nút 5 = App Windows (Windows: Task View / hiện desktop) |
| **Nút hông chuột** / Side buttons | Back/Forward trong các app không hiểu nút 4/5 (Safari, Finder, Telegram) |
| **Click giữa 2 lần** / Double middle click | Khoá màn hình |
| **% pin chuột** / Mouse battery | Hiện phần trăm pin chuột Bluetooth cạnh icon thanh menu (macOS) |
| **Song ngữ** / Bilingual | Menu Tiếng Việt / English, mặc định theo ngôn ngữ hệ thống |

Mọi thứ bật/tắt và chỉnh được trong menu trên thanh menu (macOS) hoặc khay hệ thống (Windows). Cài đặt lưu trong `UserDefaults` (`com.chillboizz.smoothwheel`) và registry.

Trackpad, Magic Mouse và chuột hi-res (gửi event liên tục, không theo nấc) được bỏ qua hoàn toàn.

## macOS

Yêu cầu: macOS 13 trở lên, Xcode command line tools.

```bash
./build.sh install
```

Lệnh này build ra `build/SmoothWheel.app`, copy vào `~/Applications` rồi mở app. Vì app ký ad-hoc (chữ ký đổi mỗi lần build), script sẽ reset quyền Accessibility — bạn cần vào **System Settings → Privacy & Security → Accessibility** bật lại SmoothWheel thì event tap mới chạy. Chạy `./build.sh` không kèm `install` thì chỉ build, không cài.

Toàn bộ app nằm trong một file: [`Sources/main.swift`](Sources/main.swift).

## Windows

Bản port Win32 bằng C thuần, một file exe, không cần runtime: [`windows/src/smoothwheel.c`](windows/src/smoothwheel.c).

Cross-compile từ macOS bằng Zig (`brew install zig`):

```bash
cd windows && ./build.sh
```

Kết quả ở `windows/dist/SmoothWheel.exe`. Exe chưa ký nên Defender/SmartScreen có thể cảnh báo — xem [`windows/README.md`](windows/README.md) để biết chi tiết và bảng tính năng đầy đủ của bản Windows.

## Giấy phép / License

[MIT](LICENSE) © chillboizz
