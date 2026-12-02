# Lịch sử thay đổi

Mọi thay đổi đáng chú ý của SmoothWheel được ghi ở đây. Số version theo dạng `MAJOR.MINOR.PATCH`: tăng **PATCH** khi chỉ sửa lỗi, **MINOR** khi thêm tính năng, **MAJOR** khi có thay đổi lớn làm khác cách dùng.

Thay đổi mới ghi vào mục **Chưa phát hành**. Khi chạy `./build.sh release`, mục đó tự thành version mới và được dùng làm ghi chú cho bản phát hành trên GitHub.

## [Chưa phát hành]

## [1.1.1] – 2026-12-02

### Thêm
- **Tự canh bộ bắt sự kiện.** Trước đây nếu hệ điều hành âm thầm tắt bộ bắt (thường sau khi máy ngủ dậy), con lăn quay lại nhảy từng nấc cho tới khi thoát và mở lại app.
  - macOS: dựng lại event tap khi máy ngủ dậy, khi quay lại phiên đăng nhập, và khi phát hiện tap không còn nhận event dù vẫn báo đang chạy. Nếu macOS tắt tap liên tục thì chờ lâu dần trước khi bật lại, không giành giật với hệ thống.
  - Windows: gắn lại mouse hook khi con trỏ di chuyển mà hook không được gọi lần nào trong 2 giây, và ngay khi máy ngủ dậy.
- **Bản phát hành đóng gói DMG**, một app chạy được trên cả Apple silicon lẫn Intel.
- `./build.sh release`: tự tăng version, build bản macOS và Windows, đóng DMG, tạo tag và đăng GitHub Release với ghi chú lấy từ file này.
- Version hiện trong Finder, hộp Giới thiệu và thuộc tính file exe Windows lấy theo bản phát hành, không còn ghi cứng.

### Thay đổi
- **Chuyển desktop quay về Ctrl + gạt ngang** (bản 1.1.0 dùng Ctrl + nút sườn).
- **Ctrl + nút sườn mở Mission Control và App Windows**: nút 4 (back) = Mission Control, nút 5 (forward) = App Windows. Trên Windows: Task View và hiện màn hình nền.
- **Ctrl + cuộn dọc không còn là cử chỉ** mà được trả lại cho app, ví dụ để zoom.
- Bản Windows: cử chỉ Ctrl + nút sườn bật sẵn (cử chỉ Ctrl + cuộn dọc cũ tắt sẵn, vì trùng zoom).
- Đổi tên cài đặt `ctrlVerticalArrows` thành `ctrlSideButtons` (Windows: `CtrlVertical` thành `CtrlSideButtons`). Nhờ vậy ai từng tắt cử chỉ Ctrl + cuộn dọc cũ sẽ không bị tắt luôn cử chỉ nút sườn mới.
- Viết lại README; tài liệu riêng của bản Windows nằm ở `windows/README.md`.

### Sửa lỗi
- Windows: gạt Ctrl + bánh xe rồi nhả Ctrl nhanh thì cửa sổ bị kéo sang nửa màn hình (Win + ←/→) thay vì chuyển desktop.
- Bấm Ctrl + nút sườn làm cử chỉ Ctrl + gạt ngang ngay sau đó không ăn trong 450 ms (cả macOS và Windows).
- Khi dựng lại bộ bắt sự kiện, xoá luôn trạng thái nút đang bị giữ, để lần nhả chuột tiếp theo không bị nuốt nhầm.

## [1.1.0] – 2026-12-01

Bản đầu tiên đưa lên GitHub, ở dạng mã nguồn, chưa có bản build phát hành.

- **macOS**: cuộn mượt cho chuột rời, chỉnh tốc độ và độ mượt riêng cho cuộn dọc và cuộn ngang, tăng tốc khi lăn nhanh, đảo chiều cuộn, Shift + lăn thành cuộn ngang.
- Ctrl + nút sườn chuyển desktop, Ctrl + cuộn dọc mở Mission Control / App Windows.
- Nút sườn làm Back / Forward trong Safari, Finder và Back trong Telegram.
- Click giữa 2 lần để khoá màn hình.
- Hiện % pin chuột Bluetooth trên thanh menu.
- Menu Tiếng Việt / English, mở cùng macOS.
- **Windows**: bản port Win32 bằng C thuần với cùng bộ tính năng (trừ % pin).
