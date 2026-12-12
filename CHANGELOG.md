# Changelog

Mọi thay đổi đáng chú ý của dự án đều được ghi ở đây.
Định dạng theo [Keep a Changelog](https://keepachangelog.com/vi/1.0.0/), dự án theo
[Semantic Versioning](https://semver.org/lang/vi/).

## [1.0.5] - 2026-12-12

### Fixed
- **One-liner `irm ... | iex` lỗi parse (`[CmdletBinding()]` Unexpected attribute):** file script có BOM UTF-8;
  khi tải bằng `irm` rồi `Invoke-Expression`, ký tự BOM đầu chuỗi khiến parser không nhận `param()` ở đầu,
  làm toàn bộ one-liner hỏng (chạy bằng file `.ps1` thì không bị vì parser file tự xử lý BOM).
  Đã chuyển các nhãn GUI còn dấu sang không dấu và gỡ BOM — file nay thuần ASCII nên chạy đúng cả hai đường
  (file `.ps1` trên mọi codepage, và `irm | iex`). Thêm test hồi quy: cấm BOM, cấm byte >127 trong file script
  và kiểm tra `ParseInput` (cơ chế parser của `iex`) không lỗi.

### Tests
- Tổng: 74 test.

## [1.0.4] - 2026-12-12

### Fixed
- **Stop-Service nuốt lỗi:** nếu đặt StartupType thành công nhưng dừng service thất bại, nay báo Warn rõ
  ("CHUA dung duoc (se dung sau reboot)") thay vì log Success trọn vẹn.
- **DNS theo default-route:** tùy chọn DNS Cloudflare nay chỉ áp cho card vật lý có default route
  (`0.0.0.0/0` hoặc `::/0`), không còn đổi mọi card vật lý đang Up; backup DNS cũng chỉ lưu các card đó.
  Không tìm thấy default route nào thì fallback về mọi card vật lý đang Up như trước.
- **Thu hẹp pattern Appx theo publisher thật** (đã đối chiếu với danh sách gói thật trên máy: 101 gói,
  không có match nhầm, các gói đích vẫn bắt đúng): `*Todos*`→`*Microsoft.Todos*`, `*Wallet*`→`*Microsoft.Wallet*`,
  `*OneConnect*`→`*Microsoft.OneConnect*`, `*TikTok*`→`*BytedancePte.Ltd.TikTok*`,
  `*MicrosoftEdge*`→`*Microsoft.MicrosoftEdge*`, `*BingNews*`/`*BingWeather*` theo `Microsoft.*`,
  Clipchamp/Spotify theo publisher, CandyCrush theo `*CandyCrushSaga*`, và các mục GetHelp/FeedbackHub/Skype/Tips/Widgets/Outlook/PowerAutomate/DevHome/Maps/Store/Search/Xbox TCUI/IdentityProvider đều thêm tiền tố publisher.
- One-liner ghim theo tag mới; ghi chú trong file `.bat` về cách truyền tham số có khoảng trắng
  (đã kiểm chứng `%*` giữ nguyên dấu ngoặc kép).

### Tests
- Thêm test hồi quy cho pattern đã thu hẹp, bộ lọc DNS default-route (IPv4+IPv6) và cảnh báo Stop-Service. Tổng: 71 test.

## [1.0.3] - 2026-12-12

### Fixed
- **Restore mặc định sai khi Apply nhiều preset khác nhau:** baseline chỉ chụp selection của lần chạy đầu
  (chạy Safe trước rồi Extreme thì Restore về baseline không hoàn lại các mục Extreme). Restore mặc định nay
  **hợp nhất mọi backup** — mỗi mục lấy bản ghi sớm nhất từng được ghi nhận; `-BackupPath` vẫn undo riêng một lần chạy.
- **GUI vòng qua xác nhận Insane:** tick tay bất kỳ mục mức Insane (kể cả ở preset thấp hơn) nay cũng qua xác nhận kép.
  Scheduled tasks đưa vào tab Gaming để bỏ tick được thay vì tự áp theo preset.
- **GUI chạy song song:** thêm busy-guard (chặn bấm Restore/đổi preset giữa lúc Apply do `DoEvents` bơm sự kiện).
- **Dry-Run Restore ghi file:** không còn sinh `Restore-Appx.ps1` khi Dry-Run.
- **Báo thành công giả còn sót:** restore DNS và khởi động lại service nay báo Warn khi thất bại;
  restore service có StartMode `Boot`/`System` được xử lý qua `sc.exe` thay vì bỏ qua im lặng;
  task ở trạng thái `Hidden` được giữ nguyên thay vì Enable.
- **Validate backup:** Restore từ chối thư mục thiếu `manifest.json` thay vì kết thúc "thành công" rỗng.
- **Registry restore giữ đúng kiểu dữ liệu gốc:** backup lưu `OriginalType` (kể cả Binary dạng base64,
  MultiString dạng mảng, QWord) và restore ghi lại đúng kiểu; nhánh xóa `(Default)` cho backup cũ chỉ xóa key khi key đã rỗng.
- **OneDrive:** Restore (từ backup Insane) tự cài lại khi máy còn sẵn `OneDriveSetup.exe`, có kiểm tra exit code;
  không còn thì báo rõ để tải từ Microsoft.
- **Script `Restore-Appx.ps1` tự sinh:** báo cáo số app khôi phục thất bại, kiểm tra winget tồn tại + exit code từng app.
- **Pattern Teams thu hẹp** từ `*Teams*` thành `*MSTeams*` (tránh bắt nhầm app bên thứ ba chứa chuỗi "teams");
  thư mục backup thêm mili-giây chống trùng tên khi chạy liên tiếp; one-liner ghim theo tag phát hành thay vì `main`;
  chặn trường hợp host thiếu `Get-AppxPackage` (PowerShell 7) với thông báo rõ thay vì im lặng bỏ qua Appx.

### Tests
- Thêm test hợp nhất nhiều backup (mỗi mục lấy gốc sớm nhất), từ chối thư mục thiếu manifest, Dry-Run không ghi file,
  restore lệch kiểu registry (String gốc vs DWord của tweak), và các helper đọc trạng thái task/power/dynamic-tick.
  Cách ly test in-memory vào tiến trình con để không làm bẩn scope của bộ test. Tổng: 66 test.

## [1.0.2] - 2026-12-11

### Fixed
- **Restore hỏng trên PowerShell 5.1 (nghiêm trọng, đã kiểm chứng thực nghiệm):** `@(... | ConvertFrom-Json)`
  gom cả mảng JSON thành 1 phần tử (2 service A,B đọc thành 1 service tên "A B") khiến service không được
  khôi phục và registry mới tạo không bị xóa. Thêm helper `Read-JsonArrayFile` (tách 2 bước) dùng cho mọi
  chỗ đọc backup JSON (registry, services, scheduled tasks, DNS, Appx đã gỡ).
- **Mất tham số khi tự nâng quyền:** `$PSBoundParameters` bên trong function là của chính function đó (luôn rỗng),
  nên chạy `-Restore` chưa có quyền Admin sẽ mở lại GUI mặc định. Đã chụp `$Script:BoundParams` ở top-level,
  dùng cho cả đường chạy file lẫn in-memory (`irm | iex` kèm tham số).
- **`sc.exe`, `bcdedit`, `powercfg`, `fsutil` báo thành công giả:** các lệnh native không ném exception khi lỗi.
  Nay kiểm tra `$LASTEXITCODE` (kể cả `/setactive` sau khi duplicate power scheme) và exit code của tiến trình
  gỡ OneDrive; lỗi sẽ báo Warn thay vì Success.
- **Teams gỡ nhầm tài khoản công ty/trường:** pattern `*Teams*` (gói MSTeams mới dùng chung cá nhân + công ty/trường)
  chuyển từ Balanced xuống Extreme, kèm cảnh báo trong mô tả và README; Balanced không còn gỡ Teams.
- **Sai kiểu/đường dẫn 3 tweak** (đối chiếu registry thật trên Windows): `TaskbarEndTask` chuyển xuống
  `...\Advanced\TaskbarDeveloperSettings`; `MouseSpeed/MouseThreshold1/2` ghi kiểu **String**;
  `GPU Priority` ghi kiểu **DWord**.
- **Game Bar Win11 không khớp pattern:** thêm pattern `*XboxGamingOverlay*` (bản hiện tại) bên cạnh `*XboxGameOverlay*` cũ.
- **Restore Point báo thành công giả:** Windows mặc định chỉ tạo 1 điểm/24h. Nay đối chiếu danh sách restore point
  trước/sau để xác minh có điểm mới thật; bị bỏ qua sẽ báo Warn rõ ràng.
- **Restore thiếu một nửa:** scheduled tasks không được bật lại, power plan/fsutil/bcdedit không về trạng thái gốc.
  Backup nay lưu trạng thái gốc của cả bốn hạng mục này và Restore trả lại tương ứng. OneDrive (Insane) vẫn không tự
  cài lại được — script báo rõ thay vì im lặng giả vờ.
- **Apply hai lần làm mất đường về nguyên bản:** backup lần đầu là **baseline**; Restore mặc định luôn về baseline
  gốc kể cả sau nhiều lần Apply (muốn undo riêng từng lần chạy thì dùng `-Restore -BackupPath <thư mục>`).

### Tests
- Thêm test hồi quy: `Read-JsonArrayFile` với mảng 0/1/2/3 phần tử, giữ tham số khi elevate (file + in-memory),
  kiểm tra dữ liệu tweak đã sửa, chọn baseline, và **vòng Apply → Restore thật** trên registry nháp HKCU
  (bắt được lỗi JSON nếu tái phát). Tổng: 52 test.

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
