# Changelog

Mọi thay đổi đáng chú ý của dự án đều được ghi ở đây.
Định dạng theo [Keep a Changelog](https://keepachangelog.com/vi/1.0.0/), dự án theo
[Semantic Versioning](https://semver.org/lang/vi/).

## [1.0.1] - 2026-12-11

### Fixed
- **Registry `(Default)` restore**: `Remove-ItemProperty` không xóa được giá trị mặc định của key
  (đã kiểm chứng thực nghiệm). Backup nay lưu thêm `KeyExisted`; khi restore, key không tồn tại
  trước đó thì xóa cả key (vd `InprocServer32` của menu chuột phải cổ điển), key đã có sẵn thì
  dùng `reg delete /ve` xóa riêng giá trị mặc định, giữ nguyên các value khác.
- **DWORD overflow**: `ConvertTo-RegistryValue` dùng Int64 trung gian + BitConverter khi ép kiểu bit,
  xử lý cả `0xFFFFFFFF`, chuỗi `4294967295` và `-1` mà không OverflowException.
- **GUI**: chuyển label hint từ TabControl sang log panel (tránh bị cắt/hiển thị sai trên một số bản .NET),
  đồng thời làm mới ảnh chụp GUI trong README.
- **Restore-Appx tự sinh**: thử đăng ký lại từ `AppXManifest.xml` còn sót trong WindowsApps trước,
  fallback cài lại từ Microsoft Store bằng **tên hiển thị** (map tên nội bộ → tên Store, vd
  `Microsoft.GamingApp` → `Xbox`) thay vì tìm bằng tên nội bộ; từ nay lưu DisplayName lúc gỡ Appx.

### Notes
- Đường one-liner `irm ... | iex` và việc ép chạy bằng Windows PowerShell 5.1 giữ nguyên chủ ý thiết kế
  (tương thích Appx/WinForms; chế độ chạy bằng file vẫn truyền đủ tham số khi tự nâng quyền).

## [1.0.0] - 2026-12-11

### Added
- GUI kiểu WinUtil (WinForms): 4 tab Debloat / Tweaks & Privacy / Services / Gaming,
  checkbox từng mục, nút ÁP DỤNG và Hoàn tác (Restore), log trực tiếp trong cửa sổ.
- 4 preset: **Safe**, **Balanced**, **Extreme** (mặc định), **Insane** — xử lý theo
  cơ chế "mức cao hơn ghi đè mức thấp hơn" cho service/registry trùng tên.
- Debloat Appx cài sẵn + Appx provisioned (Bing News, Clipchamp, Widgets, Copilot,
  Outlook mới, stub Spotify/TikTok/Disney...), với danh sách bảo vệ tuyệt đối
  (VCLibs, WebView2, WindowsAppRuntime, Start/Shell/Search Host...).
- Registry tweaks: telemetry, Advertising ID, Activity Feed, quảng cáo Start/lock screen,
  Bing search trong Start, Recall (policy `DisableAIDataAnalysis`), classic context menu,
  hiện đuôi file, End Task từ taskbar.
- Gaming & Performance: HAGS (`HwSchMode=2`), tắt Game DVR, tắt tăng tốc chuột,
  `SystemResponsiveness=0`, GPU/CPU priority cho task Games, bỏ NetworkThrottlingIndex,
  tắt Power Throttling, Ultimate Performance power plan, tắt NTFS Last Access.
- Services: theo preset tắt DiagTrack, SysMain, Windows Search Indexer, Fax,
  Remote Registry... (Insane tắt thêm Windows Update, Defender, Xbox services).
- Tắt scheduled tasks telemetry ở Extreme (Compatibility Appraiser, CEIP...).
- **An toàn & Hoàn tác**: tự tạo System Restore Point trước khi áp dụng, backup
  registry `.reg` + giá trị gốc, trạng thái gốc của service và DNS, danh sách Appx;
  nút Restore / lệnh `-Restore`; tự sinh `Restore-Appx.ps1` để cài lại app đã gỡ.
- **Dry‑Run**: xem trước toàn bộ thay đổi (`WOULD ...`) mà không đụng hệ thống,
  không cần quyền Admin.
- CLI đầy đủ: `-Preset`, `-NoGui`, `-DryRun`, `-Restore`, `-BackupPath`,
  `-SkipRestorePoint`, `-ForceInsane`, `-SetDnsCloudflare`.
- `Run-Win11Debloat.bat`: double-click để chạy — tự gỡ dấu blocked, tự xin quyền Admin,
  tự mở GUI.
- Bộ test `tests/Test-Win11Debloat.ps1` (AST parse, kiểm tra service cột sống không
  bị đụng, override preset, Appx được bảo vệ, Dry‑Run smoke cả 4 preset).
- GitHub Actions CI chạy test trên `windows-latest` mỗi push/PR.
- README tiếng Việt chi tiết + tóm tắt English, cảnh báo đỏ cho preset Insane.

### Notes
- Preset Insane tắt Defender cần tắt Tamper Protection thủ công trước (script báo rõ,
  không giả vờ thành công).
- Appx đã gỡ được cài lại best‑effort qua `Restore-Appx.ps1` tự sinh;
  khôi phục tuyệt đối dùng Restore Point của Windows.
