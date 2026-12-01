# SmoothWheel cho Windows

Bản port Win32 của SmoothWheel: C thuần, một file `.exe` duy nhất, không cần cài runtime. Icon nằm ở khay hệ thống; bấm chuột trái hoặc phải vào icon để mở menu. Menu song ngữ **Tiếng Việt / English** — lần đầu theo ngôn ngữ của Windows, sau đó theo lựa chọn trong menu.

## Tính năng

| Tính năng | Chi tiết | Mặc định |
|---|---|---|
| Smooth scroll | Chặn mỗi nấc con lăn (delta là bội số của 120), phát lại thành nhiều bước nhỏ, chậm dần kiểu ease-out, đồng bộ theo frame (`DwmFlush`). Delta không phải bội 120 (touchpad, con lăn hi-res) và input do app khác giả lập thì để nguyên | Bật |
| Tăng tốc | Các nấc cách nhau < 90 ms tăng hệ số thêm 0,35 mỗi nấc, tối đa ×6. Đổi chiều thì dừng ngay đoạn đang trôi | Có |
| Đảo chiều cuộn | Đảo cả cuộn dọc lẫn cuộn ngang | Tắt |
| Tốc độ / độ mượt **riêng cho cuộn dọc và cuộn ngang** | Cửa sổ "Tốc độ & độ mượt…" có 4 thanh trượt: tốc độ 25–500 % của một nấc, độ mượt 10–350 ms. Có nút "Đặt lại mặc định" | 100 %, 70 ms |
| Shift + lăn | Thành cuộn ngang (dùng tốc độ/độ mượt của cuộn ngang) | Có |
| Ctrl + gạt ngang | Win+Ctrl+←/→: chuyển desktop ảo, tối đa một lần mỗi 450 ms | Bật |
| Ctrl + nút sườn chuột | XBUTTON1 = Task View (Win+Tab), XBUTTON2 = hiện màn hình nền (Win+D). Nhả Ctrl ảo trong lúc gửi phím, vì Win+Ctrl+D sẽ tạo desktop mới. Không có cooldown: mỗi lần bấm là một lần | Bật |
| Đảo chiều Ctrl | Áp dụng cho cả 2 cử chỉ Ctrl ở trên | Tắt |
| Nút hông chuột | Chỉ áp dụng cho app nằm trong bảng `SIDE_BUTTON_APPS`, hiện chỉ có `Telegram.exe`: nút Back gửi phím Esc. Trình duyệt và Explorer đã tự hỗ trợ nút hông | Bật |
| Click giữa 2 lần | `LockWorkStation()`. Click thứ nhất vẫn tới app như bình thường, chỉ click thứ hai (trong thời gian double-click của hệ thống) bị chặn | Bật |
| Giữ phím bổ trợ | Con lăn: Ctrl/Alt/Win + lăn (trừ các cử chỉ Ctrl ở trên) để nguyên cho app, ví dụ zoom. Nút hông và click giữa: đang giữ Ctrl/Alt/Win/Shift thì không can thiệp | — |
| Mở cùng Windows | `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` | Tắt |
| Chỉ một bản chạy | Mutex `Local\SmoothWheel-chillboizz` | — |

Cài đặt lưu ở `HKCU\Software\chillboizz\SmoothWheel` (kiểu DWORD). App không cần quyền admin.

## Mã nguồn

| File | Nội dung |
|---|---|
| `src/smoothwheel.c` | Toàn bộ app, C thuần + Win32 API |
| `src/resource.rc` | Icon, manifest, VERSIONINFO |
| `src/app.manifest` | Common Controls v6, asInvoker, dpiAware, supportedOS Win10/11 |
| `src/SmoothWheel.ico` | Icon, 9 kích thước |
| `build.sh`, `make_ico.swift` | Script cross-compile **chạy trên macOS**, không dùng trên Windows |

## Build

Cross-compile từ macOS bằng Zig (`brew install zig`):

```bash
cd windows && ./build.sh
```

Kết quả: `dist/SmoothWheel.exe` (x64). Link với `user32 gdi32 shell32 advapi32 comctl32 dwmapi`, subsystem `windows`.

Build trực tiếp trên Windows thì dùng Visual Studio Build Tools (`cl` + `rc`) hoặc `winget install zig.zig` với cùng bộ cờ ở trên.

## Defender / SmartScreen

Exe chưa được ký số, lại cài mouse hook (`WH_MOUSE_LL`) và gửi phím (`SendInput`) — đúng kiểu hành vi mà Microsoft Defender hay báo nhầm (thường là `Trojan:Win32/Wacatac`). File tải từ Internet còn bị gắn thêm Zone.Identifier nên Windows chặn luôn khi mở.

Nếu gặp lỗi "Windows cannot access the specified device, path, or file":

```powershell
Get-MpThreatDetection                    # xem Defender có cách ly file không
Get-Item .\SmoothWheel.exe -Stream *     # xem có Zone.Identifier không
Unblock-File .\SmoothWheel.exe           # gỡ dấu "tải từ Internet"
```

Cách bền hơn là tự build trên máy mình, hoặc ký exe bằng chứng chỉ tự tạo.

## Khi sửa code

Giữ cả hai ngôn ngữ cho mọi chữ hiện trên giao diện (macro `TR(vi, en)`).
