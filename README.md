# SmoothWheel

Cuộn mượt cho chuột rời trên macOS và Windows, kèm vài cử chỉ chuột tiện dụng.
*Smooth scrolling and handy gestures for regular mice on macOS and Windows.*

<img src="Icon/preview.png" alt="SmoothWheel" width="128">

Trackpad cuộn mượt sẵn, còn chuột rời thì nhảy từng nấc. SmoothWheel chặn mỗi nấc con lăn và phát lại thành một chuỗi bước cuộn nhỏ, chậm dần ở cuối, nên cảm giác gần giống trackpad.

## Cài đặt

Tải file ở trang **[Releases](https://github.com/chillboizz/SmoothWheel/releases/latest)**.

### macOS 13 trở lên (Apple silicon và Intel)

1. Mở `SmoothWheel-x.y.z.dmg`, kéo **SmoothWheel** vào **Applications**.
2. Mở app. Vì app chưa được Apple công chứng, macOS sẽ chặn lần đầu: vào **System Settings → Privacy & Security**, bấm **Open Anyway**.
3. Bật SmoothWheel trong **System Settings → Privacy & Security → Accessibility**.

Quyền Accessibility cho phép app đọc và thay thế event chuột; app không đọc bàn phím. Mỗi lần cập nhật lên bản mới cần bật lại quyền này, vì macOS coi bản mới là một app khác.

### Windows 10 và 11

Tải `SmoothWheel-x.y.z-windows-x64.exe` và chạy, không cần cài. Nếu Defender hoặc SmartScreen chặn, xem [cách xử lý](windows/README.md#defender--smartscreen).

## Tính năng

Mọi tính năng bật/tắt được trong menu ở thanh menu (macOS) hoặc khay hệ thống (Windows).

| Tính năng | Cách dùng | Ghi chú |
|---|---|---|
| Cuộn mượt | Tự động | Chỉnh tốc độ và độ mượt riêng cho cuộn dọc và cuộn ngang |
| Tăng tốc | Lăn nhanh | Mỗi nấc đi xa hơn, tối đa ×6 |
| Đảo chiều cuộn | Bật trong menu | Chỉ áp dụng cho chuột, trackpad giữ nguyên |
| Cuộn ngang | Shift + lăn | |
| Chuyển desktop | Ctrl + gạt con lăn sang trái/phải | |
| Mission Control | Ctrl + nút sườn 4 (back) | Windows: Task View |
| App Windows | Ctrl + nút sườn 5 (forward) | Windows: hiện màn hình nền |
| Back / Forward | Nút sườn | Cho app không tự hiểu nút sườn: Safari, Finder (macOS) và Telegram (chỉ Back) |
| Khoá màn hình | Click giữa 2 lần | |
| % pin chuột Bluetooth | Hiện cạnh icon | Chỉ macOS |
| Mở cùng hệ thống | Bật trong menu | |

Có thể đảo hướng các cử chỉ Ctrl. Menu có Tiếng Việt và English.

### Lưu ý

- SmoothWheel không đụng vào trackpad, Magic Mouse và input do app khác giả lập.
- Khi giữ Cmd, Option, Ctrl (Windows: Ctrl, Alt, Win) mà lăn hoặc bấm nút, app để nguyên cho ứng dụng đang dùng, ví dụ để zoom. Ngoại lệ là các cử chỉ Ctrl ở bảng trên.
- Trên Windows, chuột con lăn hi-res được để nguyên vì hệ điều hành đã cuộn mượt sẵn.
- Tắt **"Bật smooth scroll"** chỉ tắt cuộn mượt; các cử chỉ có công tắc riêng.
- Nếu hệ điều hành tạm tắt bộ bắt chuột của app (thường sau khi máy ngủ dậy), app tự bật lại, không cần mở lại.

Lịch sử thay đổi: [CHANGELOG.md](CHANGELOG.md). Chi tiết riêng bản Windows: [windows/README.md](windows/README.md).

## Build từ mã nguồn

Cần Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh            # build build/SmoothWheel.app
./build.sh install    # build, chép vào ~/Applications và mở
```

`install` hỏi mật khẩu Mac để xoá quyền Accessibility của bản cũ; sau đó bật lại quyền cho bản mới. Bản Windows cross-compile từ macOS bằng Zig (`brew install zig`): `windows/build.sh`.

Mã nguồn: app macOS nằm gọn trong [`Sources/main.swift`](Sources/main.swift), bản Windows là C thuần trong [`windows/src/smoothwheel.c`](windows/src/smoothwheel.c).

Phát hành bản mới: ghi thay đổi vào mục **Chưa phát hành** của [CHANGELOG.md](CHANGELOG.md) rồi chạy `./build.sh release`. Các tuỳ chọn tăng version và `--dry-run` được ghi ở đầu file [`build.sh`](build.sh).

## Giấy phép

[MIT](LICENSE) © chillboizz
