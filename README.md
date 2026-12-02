# SmoothWheel

Cuộn mượt cho chuột rời trên macOS và Windows — *smooth scrolling for regular mice on macOS and Windows.*

<img src="Icon/preview.png" alt="SmoothWheel" width="128">

Trackpad và Magic Mouse cuộn mượt sẵn, còn chuột rời thì nhảy từng nấc cứng. SmoothWheel chặn từng nấc con lăn, nuốt nó đi, rồi phát lại thành một chuỗi bước cuộn nhỏ chậm dần (ease-out) — cảm giác như trackpad. Kèm theo là vài cử chỉ chuột: chuyển desktop, Mission Control, Back/Forward bằng nút sườn, khoá màn hình.

*A trackpad or Magic Mouse scrolls smoothly; a regular mouse jumps a notch at a time. SmoothWheel intercepts each wheel notch, swallows it, and replays it as a stream of small scroll steps with an ease-out glide — plus a few mouse gestures: switch desktops, Mission Control, Back/Forward on the side buttons, lock screen.*

## Tải về / Download

Tải bản mới nhất ở trang **[Releases](https://github.com/chillboizz/SmoothWheel/releases/latest)**.

**macOS** — 13 trở lên, chạy được trên cả Apple silicon và Intel:

1. Mở file `SmoothWheel-x.y.z.dmg`, kéo **SmoothWheel** vào **Applications**.
2. Mở lần đầu: app chưa được Apple công chứng nên macOS sẽ chặn. Vào **System Settings → Privacy & Security**, kéo xuống, bấm **Open Anyway**.
3. Cấp quyền **Accessibility** khi app hỏi (**System Settings → Privacy & Security → Accessibility** → bật SmoothWheel).

App cần quyền Accessibility vì phải đọc và chặn event chuột trên toàn hệ thống, rồi phát ra event cuộn và phím tắt thay thế. Nó không đọc bàn phím.

Cập nhật lên bản mới thì phải bật lại quyền Accessibility: mỗi bản được ký riêng nên macOS coi là một app mới.

**Windows** — 10 và 11: tải `SmoothWheel-x.y.z-windows-x64.exe` rồi chạy, không cần cài. Nếu Defender hoặc SmartScreen chặn, xem [cách xử lý](windows/README.md#defender--smartscreen).

Những gì thay đổi qua từng bản: xem **[CHANGELOG.md](CHANGELOG.md)**.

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

SmoothWheel tự canh bộ bắt sự kiện của mình: khi macOS hoặc Windows âm thầm tắt nó (thường sau khi máy ngủ dậy), app tự gắn lại — không cần thoát và mở lại.

Mục **"Bật smooth scroll"** trong menu chỉ tắt phần cuộn mượt. Các cử chỉ Ctrl, nút sườn và khoá màn hình có công tắc riêng và vẫn chạy khi tắt cuộn mượt.

## Build từ mã nguồn / Build from source

Cần Xcode Command Line Tools (`xcode-select --install`). Bản Windows cross-compile từ macOS bằng Zig (`brew install zig`).

| Lệnh | Việc làm |
|---|---|
| `./build.sh` | Build `build/SmoothWheel.app` cho chip của máy đang dùng |
| `./build.sh install` | Build, chép vào `~/Applications` rồi mở app |
| `UNIVERSAL=1 ./build.sh` | Build một app chạy được cả Apple silicon lẫn Intel |
| `windows/build.sh` | Build `windows/dist/SmoothWheel.exe` |

`./build.sh install` sẽ hỏi **mật khẩu Mac** để xoá quyền Accessibility của bản cũ. Sau đó vào **System Settings → Privacy & Security → Accessibility** bật lại SmoothWheel. Cần bật lại sau **mỗi lần build**, vì app được ký ad-hoc nên chữ ký đổi mỗi lần.

Toàn bộ app macOS nằm trong một file: [`Sources/main.swift`](Sources/main.swift). Bản Windows là C thuần: [`windows/src/smoothwheel.c`](windows/src/smoothwheel.c); chi tiết riêng của nó ở [`windows/README.md`](windows/README.md).

## Phát hành / Release

1. Ghi những gì đã đổi vào mục **Chưa phát hành** trong [`CHANGELOG.md`](CHANGELOG.md), rồi commit.
2. Chạy:

```bash
./build.sh release
```

Version **tự tăng** từ tag `vX.Y.Z` mới nhất:

| Lệnh | Ví dụ | Dùng khi |
|---|---|---|
| `./build.sh release` | 1.2.3 → 1.2.4 | Chỉ sửa lỗi |
| `./build.sh release minor` | 1.2.3 → 1.3.0 | Thêm tính năng |
| `./build.sh release major` | 1.2.3 → 2.0.0 | Thay đổi lớn |
| `./build.sh release 1.5.0` | → 1.5.0 | Chọn version cụ thể (phải cao hơn bản trước) |

Script build bản universal, đóng `build/SmoothWheel-x.y.z.dmg`, build kèm exe Windows nếu máy có Zig. Sau đó nó biến mục **Chưa phát hành** trong CHANGELOG thành mục của version mới, commit, tạo tag, push và đăng GitHub Release. Ghi chú của bản phát hành gồm hướng dẫn cài và nội dung mục đó.

Script dừng **trước khi build** nếu: chưa cài hoặc chưa đăng nhập GitHub CLI (`brew install gh && gh auth login`), không ở nhánh `main`, còn thay đổi chưa commit, hoặc mục **Chưa phát hành** đang trống.

Thêm `--dry-run` để build DMG và xem trước ghi chú phát hành mà không đổi CHANGELOG, không tag, không push, không đăng.

## Giấy phép / License

[MIT](LICENSE) © chillboizz
