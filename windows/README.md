# SmoothWheel cho Windows

Bản port Win32 của SmoothWheel: C thuần, một file `.exe` duy nhất, không cần cài runtime, không cần quyền admin. Chạy trên Windows 10 và 11.

Icon nằm ở khay hệ thống; bấm chuột trái hoặc phải vào icon để mở menu. Menu song ngữ **Tiếng Việt / English** — lần đầu theo ngôn ngữ của Windows, sau đó theo lựa chọn trong menu.

## Tính năng

| Tính năng | Chi tiết | Mặc định |
|---|---|---|
| Cuộn mượt | Chặn mỗi nấc con lăn (delta là bội số của 120), phát lại thành nhiều bước nhỏ chậm dần kiểu ease-out, đồng bộ theo frame (`DwmFlush`) | Bật |
| Tốc độ & độ mượt | Cửa sổ "Tốc độ & độ mượt…" có 4 thanh trượt, chỉnh riêng cuộn dọc và cuộn ngang: tốc độ 25–500 % của một nấc, độ mượt 10–350 ms. Nút "Đặt lại mặc định" chỉ đặt lại 4 thanh trượt này | 100 %, 70 ms |
| Tăng tốc | Các nấc cách nhau < 90 ms tăng hệ số thêm 0,35 mỗi nấc, tối đa ×6. Đổi chiều thì dừng ngay đoạn đang trôi | Luôn bật |
| Đảo chiều cuộn | Đảo cả cuộn dọc lẫn cuộn ngang | Tắt |
| Shift + lăn | Thành cuộn ngang, dùng tốc độ và độ mượt của cuộn ngang | Luôn bật |
| Ctrl + gạt ngang | Win+Ctrl+←/→: chuyển desktop ảo. Tối đa một lần mỗi 450 ms, để một cú gạt chỉ chuyển một desktop | Bật |
| Ctrl + nút sườn | Nút 4 (XBUTTON1) = Task View (Win+Tab), nút 5 (XBUTTON2) = hiện màn hình nền (Win+D). Mỗi lần bấm là một lần, không có cooldown | Bật |
| Đảo chiều cử chỉ Ctrl | Lật hướng cả hai cử chỉ Ctrl ở trên | Tắt |
| Nút sườn: Back | Chỉ áp dụng cho app trong bảng `SIDE_BUTTON_APPS`, hiện chỉ có `Telegram.exe`: nút 4 gửi phím Esc. Trình duyệt và Explorer tự hiểu nút sườn nên không cần | Bật |
| Click giữa 2 lần | Khoá màn hình (`LockWorkStation()`). Click thứ nhất vẫn tới app như bình thường, chỉ click thứ hai (trong thời gian double-click của hệ thống) bị chặn | Bật |
| Mở cùng Windows | Ghi vào `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` | Tắt |
| Tự gắn lại hook | Windows âm thầm gỡ hook nếu nó chạy quá `LowLevelHooksTimeout`. Mỗi 2 giây app kiểm: con trỏ có di chuyển mà hook không được gọi lần nào thì gắn lại (tối đa 10 giây một lần). Cũng gắn lại ngay khi máy ngủ dậy | Luôn bật |
| Chỉ một bản chạy | Mutex `Local\SmoothWheel-chillboizz` | — |

Cài đặt lưu ở `HKCU\Software\chillboizz\SmoothWheel` (kiểu DWORD).

### Những gì SmoothWheel để nguyên

- **Touchpad và chuột con lăn hi-res** — delta không phải bội số của 120 nghĩa là Windows đã gửi bước nhỏ sẵn. Vì vậy với con lăn ngang hi-res, Ctrl + gạt ngang cũng không chuyển desktop.
- **Input do app khác giả lập** (`LLMHF_INJECTED`) — không đụng vào.
- **Ctrl / Alt / Win + lăn** — để nguyên cho app, ví dụ để zoom. Ngoại lệ là Ctrl + gạt ngang.
- **Nút sườn và click giữa khi đang giữ Ctrl / Alt / Win / Shift** — để nguyên cho app. Ngoại lệ là Ctrl + nút sườn.

Mục **"Bật smooth scroll"** chỉ tắt phần cuộn mượt. Các cử chỉ Ctrl, nút sườn và khoá màn hình có công tắc riêng và vẫn chạy khi tắt cuộn mượt.

## Mã nguồn

| File | Nội dung |
|---|---|
| `src/smoothwheel.c` | Toàn bộ app, C thuần + Win32 API |
| `src/resource.rc` | Icon, manifest, VERSIONINFO |
| `src/app.manifest` | Common Controls v6, asInvoker, dpiAware, supportedOS Win10/11 |
| `src/SmoothWheel.ico` | Icon, 9 kích thước |
| `build.sh`, `make_ico.swift` | Script cross-compile **chạy trên macOS** |

## Build

Cross-compile từ macOS bằng Zig (`brew install zig`):

```bash
cd windows && ./build.sh
```

Kết quả: `dist/SmoothWheel.exe` (x64). Version ghi trong exe (hộp Giới thiệu và thuộc tính file) lấy từ tag `vX.Y.Z` mới nhất, hoặc từ biến `VERSION` nếu có.

Build trực tiếp trên Windows bằng Visual Studio Build Tools (`cl` + `rc`) hoặc Zig (`winget install zig.zig`). Link với `user32 gdi32 shell32 advapi32 comctl32 dwmapi`, subsystem `windows`.

## Defender / SmartScreen

Exe chưa được ký số, lại cài mouse hook (`WH_MOUSE_LL`) và gửi phím (`SendInput`) — đúng kiểu hành vi Microsoft Defender hay báo nhầm, thường là `Trojan:Win32/Wacatac`. File tải từ Internet còn bị gắn Zone.Identifier nên Windows có thể chặn ngay khi mở.

Nếu gặp lỗi *"Windows cannot access the specified device, path, or file"*, mở PowerShell trong thư mục chứa exe:

```powershell
Get-MpThreatDetection                    # xem Defender có cách ly file không
Get-Item .\SmoothWheel.exe -Stream *     # xem có Zone.Identifier không
Unblock-File .\SmoothWheel.exe           # gỡ dấu "tải từ Internet"
```

Cách chắc chắn hơn là tự build trên máy mình.

## Khi sửa code

Mọi chữ hiện trên giao diện phải có cả hai ngôn ngữ, viết qua macro `TR(vi, en)`.
