# SmoothWheel

Cuộn mượt cho chuột rời trên macOS và Windows — *smooth scrolling for regular mice on macOS and Windows.*

<img src="Icon/preview.png" alt="SmoothWheel" width="128">

Trackpad và Magic Mouse cuộn mượt sẵn, còn chuột rời thì nhảy từng nấc cứng. SmoothWheel chặn từng nấc con lăn, nuốt nó đi, rồi phát lại thành một chuỗi bước cuộn nhỏ chậm dần (ease-out) — cảm giác như trackpad. Kèm theo là vài cử chỉ chuột: chuyển desktop, Mission Control, Back/Forward bằng nút sườn, khoá màn hình.

*A trackpad or Magic Mouse scrolls smoothly; a regular mouse jumps a notch at a time. SmoothWheel intercepts each wheel notch, swallows it, and replays it as a stream of small scroll steps with an ease-out glide — plus a few mouse gestures: switch desktops, Mission Control, Back/Forward on the side buttons, lock screen.*

## Tính năng / Features

| | macOS | Windows |
|---|---|---|
| **Cuộn mượt** | ✓ | ✓ |
| **Tốc độ & độ mượt**, chỉnh riêng cuộn dọc và cuộn ngang | 10–300 px/nấc, 10–350 ms<br>mặc định 60 px, 70 ms | 25–500 % một nấc, 10–350 ms<br>mặc định 100 %, 70 ms |
| **Tăng tốc** — lăn nhanh thì mỗi nấc đi xa hơn | Các nấc cách nhau < 90 ms: +0,35 mỗi nấc, tối đa ×6 | như macOS |
| **Đảo chiều cuộn** | Cả dọc lẫn ngang, chỉ chuột — trackpad giữ nguyên | như macOS |
| **Shift + lăn** | Thành cuộn ngang | như macOS |
| **Ctrl + gạt ngang** | Chuyển desktop trái / phải | Chuyển desktop ảo (Win+Ctrl+←/→) |
| **Ctrl + nút sườn** | Nút 4 (back) = Mission Control<br>Nút 5 (forward) = App Windows | Nút 4 = Task View<br>Nút 5 = hiện màn hình nền |
| **Đảo chiều cử chỉ Ctrl** | Lật hướng cả hai cử chỉ trên | như macOS |
| **Nút sườn: Back / Forward** cho app không tự hiểu nút 4/5 | Safari, Finder: Back + Forward<br>Telegram: chỉ Back (Esc) | Telegram: chỉ Back (Esc)<br>Trình duyệt và Explorer tự hiểu nút sườn |
| **Click giữa 2 lần** | Khoá màn hình | Khoá màn hình |
| **% pin chuột Bluetooth** cạnh icon | ✓ | — |
| **Mở cùng hệ thống** | ✓ | ✓ |
| **Menu Tiếng Việt / English** | Mặc định theo ngôn ngữ hệ thống | như macOS |

Mọi tính năng đều bật/tắt được trong menu trên thanh menu (macOS) hoặc khay hệ thống (Windows).

### Những gì SmoothWheel để nguyên

- **Trackpad và Magic Mouse** — đã gửi event cuộn liên tục nên không cần làm mượt, SmoothWheel không đụng vào.
- **Chuột con lăn hi-res** (Logitech MX và tương tự) — macOS vẫn làm mượt; Windows để nguyên vì hệ điều hành đã gửi các bước nhỏ sẵn.
- **Cmd / Ctrl / Option + lăn** (Windows: Ctrl / Alt / Win + lăn) — giữ nguyên cho app, ví dụ để zoom. Ngoại lệ duy nhất là Ctrl + gạt ngang.
- **Nút sườn và click giữa khi đang giữ phím bổ trợ** — giữ nguyên cho app. Ngoại lệ duy nhất là Ctrl + nút sườn.

Mục **"Bật smooth scroll"** trong menu chỉ tắt phần cuộn mượt. Các cử chỉ Ctrl, nút sườn và khoá màn hình có công tắc riêng và vẫn chạy khi tắt cuộn mượt.

## macOS

Yêu cầu: macOS 13 trở lên và Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh install
```

Lệnh này build `build/SmoothWheel.app`, chép vào `~/Applications` rồi mở app. Giữa chừng script sẽ hỏi **mật khẩu Mac** để reset quyền Accessibility cũ.

Sau đó vào **System Settings → Privacy & Security → Accessibility** và bật SmoothWheel. Cần bật lại sau **mỗi lần build**, vì app ký ad-hoc nên chữ ký đổi mỗi lần build và macOS coi đó là app mới.

App cần quyền Accessibility vì phải đọc và chặn event chuột trên toàn hệ thống, rồi phát ra event cuộn và phím tắt thay thế. Nó không đọc bàn phím.

Chỉ build mà không cài: `./build.sh`. Toàn bộ app nằm trong một file: [`Sources/main.swift`](Sources/main.swift).

## Windows

Bản port Win32 viết bằng C thuần — một file `.exe`, không cần cài runtime, không cần quyền admin. Mã nguồn: [`windows/src/smoothwheel.c`](windows/src/smoothwheel.c).

Cross-compile từ macOS bằng Zig (`brew install zig`):

```bash
cd windows && ./build.sh
```

Kết quả ở `windows/dist/SmoothWheel.exe`. Exe chưa được ký số nên Defender hoặc SmartScreen có thể chặn. Cách xử lý, cách build trực tiếp trên Windows và chi tiết từng tính năng: xem [`windows/README.md`](windows/README.md).

## Giấy phép / License

[MIT](LICENSE) © chillboizz
