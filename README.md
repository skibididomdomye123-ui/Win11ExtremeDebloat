# 🚀 Win11 Extreme Debloat

**Công cụ debloat & tối ưu Windows 11 cực đoan theo phong cách WinUtil — GUI chọn preset, chạy Dry-Run xem trước, tự tạo Restore Point + backup để Hoàn tác bất cứ lúc nào.**

Gỡ ứng dụng rác cài sẵn (Bing News, Clipchamp, Widgets, Copilot, Candy Crush...), tắt telemetry/quảng cáo/Recall theo dõi, tắt service thừa làm chậm máy, và tinh chỉnh chuyên sâu cho gaming: HAGS, tắt Game DVR, tắt tăng tốc chuột, Ultimate Performance power plan.

![License](https://img.shields.io/badge/License-MIT-green)
![Windows 11](https://img.shields.io/badge/Windows-11-blue)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-lightgrey)

## ⚡ Chạy ngay bằng 1 dòng lệnh (khuyên dùng — không cần tải file)

Mở **PowerShell** (không cần mở sẵn quyền Admin, script sẽ tự xin quyền), dán nguyên dòng này rồi Enter:

```powershell
irm https://raw.githubusercontent.com/skibididomdomye123-ui/Win11ExtremeDebloat/v1.0.3/Win11Debloat.ps1 | iex
```

GUI sẽ mở với preset **Extreme** được tick sẵn. Tick thêm **Dry‑Run** ở lần đầu để xem trước mọi thay đổi, ưng ý mới bỏ tick Dry‑Run và nhấn **ÁP DỤNG**. (One-liner ghim theo tag `v1.0.3` để bản chạy luôn khớp bản Release.)

> Thích tải file về máy cho chắc? Xuống mục [Releases](https://github.com/skibididomdomye123-ui/Win11ExtremeDebloat/releases) tải `Win11ExtremeDebloat-v1.0.0.zip` (chỉ gồm 2 file `.bat` + `.ps1`), giải nén rồi double-click `Run-Win11Debloat.bat`.

![Giao diện Win11 Extreme Debloat](docs/screenshot-gui.png)

*Giao diện chính: chọn Preset ở trên, tick/bỏ tick từng mục ở 4 tab, xem Dry‑Run trước khi áp dụng thật. Nút Hoàn tác dùng lại backup đã tạo.*

---

## ⚡ Dùng nhanh nhất (khuyến nghị cho người mới)

1. Tải repo này về (nút **Code → Download ZIP** trên GitHub), giải nén.
2. **Double-click `Run-Win11Debloat.bat`** — script tự xin quyền Admin và mở GUI.
3. Để nguyên tick **"Tạo Restore Point"**, tick thêm **"Xem trước (Dry‑Run)"** và nhấn **ÁP DỤNG** lần đầu để xem mọi thay đổi sắp xảy ra.
4. Ưng ý → bỏ tick Dry‑Run → **ÁP DỤNG** → khởi động lại máy.

> ⚠️ Đừng chạy thẳng file `.ps1` bằng double-click (Windows sẽ mở bằng Notepad). File `.bat` mới là đường tắt đúng.

## 🖥️ Cách dùng cho dân kỹ thuật (CLI)

```powershell
# Xem trước, không đụng vào hệ thống (không cần Admin)
.\Win11Debloat.ps1 -Preset Extreme -NoGui -DryRun

# Áp dụng thật preset Extreme (mặc định)
.\Win11Debloat.ps1 -Preset Extreme -NoGui

# Preset Insane (bắt buộc xác nhận -ForceInsane khi chạy tự động)
.\Win11Debloat.ps1 -Preset Insane -NoGui -ForceInsane

# Hoàn tác mặc định: hợp nhất mọi backup, mỗi mục về trạng thái gốc sớm nhất từng được ghi nhận
.\Win11Debloat.ps1 -Restore

# Hoàn tác từ một backup cụ thể
.\Win11Debloat.ps1 -Restore -BackupPath "C:\...\backups\20261211-120000-Extreme"
```

Chạy test (parse + an toàn + Dry‑Run cả 4 preset):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-Win11Debloat.ps1
```

## 🎚️ Bốn preset

| Preset | Mức độ | Gỡ Appx | Điểm nổi bật |
|---|---|---|---|
| **Safe** | Nhẹ | Bing News/Weather, Solitaire, Clipchamp, Spotify/TikTok/Disney stub, Skype, Feedback Hub... | Hiện đuôi file, classic context menu, End Task từ taskbar, Ultimate Performance |
| **Balanced** | Vừa | + Cortana, Xbox App cũ, Microsoft To Do | Tắt telemetry/DiagTrack, quảng cáo Start & lock screen, tắt Bing search trong Start, **tắt Game DVR**, tắt tăng tốc chuột, bật HAGS |
| **Extreme** ⭐ | Mạnh (mặc định) | + Widgets, Copilot app, Outlook mới, Dev Home, Power Automate, Windows Maps, **Teams (MSTeams)** | + Tắt SysMain, **Windows Search Indexer**, Fax, Remote Registry; Spooler→Manual; tắt Recall (policy `DisableAIDataAnalysis`); VisualFX = Best performance; gỡ giới hạn mạng cho game. ⚠️ Teams mới dùng chung cho cả tài khoản công ty/trường học — bỏ tick mục Teams trong GUI nếu bạn dùng Teams công ty |
| **Insane** ☠️ | Naked | + Xbox app/Game Bar, **Microsoft Store**, Windows Search app, Edge provisioned | + **Tắt Windows Update**, tắt Defender realtime, gỡ OneDrive, tắt Print Spooler hẳn. Chỉ cho máy test/máy phụ |

⭐ **Extreme là preset được khuyến nghị**: mạnh nhất mà vẫn dùng hằng ngày an toàn — Windows Update, Defender, Microsoft Store và Xbox Services vẫn nguyên vẹn.

## 🛡️ An toàn & Hoàn tác (quan trọng nhất)

Trước mỗi lần áp dụng thật (trừ Dry‑Run), script tự động:

1. **Tạo System Restore Point** tên `Win11Debloat-<Preset>-<giờ>` (bỏ qua được bằng `-SkipRestorePoint` / bỏ tick trong GUI). Windows mặc định chỉ tạo 1 điểm/24h nên script **kiểm chứng có điểm mới thật** sau khi tạo — nếu bị Windows bỏ qua sẽ báo Warn rõ ràng thay vì báo thành công giả.
2. **Backup registry**: xuất cả khóa `.reg` và lưu **giá trị gốc** của từng tweak vào `registry-original-values.json`.
3. **Lưu trạng thái gốc của service** (`services-backup.json`), **scheduled tasks**, **power scheme đang active**, `disablelastaccess` (fsutil), `disabledynamictick` (bcdedit) và DNS gốc nếu bạn tick đổi DNS.
4. Lưu danh sách Appx trước khi gỡ và danh sách đã gỡ (`removed-appx.json`).

Muốn quay lại? Nhấn nút **Hoàn tác (Restore)** trong GUI hoặc chạy `-Restore`. Restore mặc định sẽ **hợp nhất mọi thư mục backup**: mỗi registry value, service, scheduled task... được trả về trạng thái gốc *sớm nhất từng được ghi nhận* (bản ghi đầu tiên của mục đó trong bất kỳ backup nào) — kể cả khi bạn chạy Safe trước rồi Extreme sau, hoặc Apply nhiều lần, đường về nguyên bản vẫn nguyên vẹn. Muốn chỉ undo riêng một lần chạy cụ thể, dùng `-Restore -BackupPath <thư mục backup đó>` để khôi phục đúng theo backup của lần chạy đó. Script sẽ import registry, trả service + scheduled tasks + power plan + fsutil + dynamic tick + DNS về trạng thái gốc, và **sinh sẵn `Restore-Appx.ps1`** (hợp nhất danh sách Appx đã gỡ từ mọi backup) để cài lại các Appx đã gỡ.

⚠️ **Giới hạn trung thực**: Appx đã gỡ không thể tự khôi phục 100% bằng script (gói Store phải cài lại từ kho Microsoft). Với preset **Insane** đã gỡ OneDrive: Restore sẽ tự cài lại *nếu máy còn sẵn `OneDriveSetup.exe`*; không còn thì hãy tải OneDriveSetup từ Microsoft hoặc dùng Restore Point của Windows. Nếu cần khôi phục tuyệt đối, dùng chính Restore Point (`rstrui.exe`) — đó là lý do bước 1 luôn bật mặc định.

Toàn bộ backup nằm ở `backups\<thời gian>-<Preset>\` cạnh file script (nếu thư mục đó chỉ-đọc thì tự chuyển sang `Desktop\Win11Debloat-Backups\`). Log chạy nằm ở `Win11Debloat-Log*.txt` trên Desktop.

### Nguyên tắc cứng (không preset nào phá)

- Không bao giờ tắt các service cột sống: `RpcSs`, `DcomLaunch`, `PlugPlay`, `Power`, `EventLog`, `CryptSvc`, `AppXSvc`, `TokenBroker`...
- Không bao giờ gỡ các gói hệ thống sống còn: VCLibs, UI.Xaml, NET.Native, **WebView2 Runtime**, WindowsAppRuntime, StartMenu/Shell/Search Host.

## 🎮 Nhóm Gaming & Performance gồm những gì?

- **Hardware-Accelerated GPU Scheduling (HAGS)** — `HwSchMode=2` (cần reboot).
- **Tắt Game DVR** ghi hình nền (policy + GameConfigStore) — giải phóng GPU/CPU khi chơi.
- **Tắt tăng tốc chuột** ("Enhance pointer precision") — chuẩn cho FPS.
- `SystemResponsiveness=0`, nâng GPU/CPU Priority cho task Games, gỡ `NetworkThrottlingIndex`, tắt Power Throttling.
- **`MenuShowDelay=0`**, tắt trì hoãn khởi động ứng dụng, tắt NTFS Last Access Time.
- Kích hoạt **Ultimate Performance** power plan.
- Tùy chọn: đổi DNS Cloudflare `1.1.1.1` (mặc định **tắt**, tick trong GUI hoặc `-SetDnsCloudflare`).

## ☠️ Cảnh báo đỏ cho preset INSANE

Preset này **cố ý** làm Windows "trần trụi": mất cập nhật bảo mật, mất Defender realtime, mất Store (không cài thêm được app Store), mất Xbox/Game Pass, không in được. Một số bước còn cần thao tác tay:

- **Defender**: Windows tự khóa bằng *Tamper Protection*. Muốn tắt thật: vào **Windows Security → Virus & threat protection → Manage settings → tắt Tamper Protection**, rồi chạy lại Insane. Script sẽ báo rõ nếu bị chặn chứ không giả vờ thành công.
- **Edge**: chỉ gỡ bản provisioned; WebView2 Runtime được bảo vệ tuyệt đối để không vỡ ứng dụng của bên thứ ba.
- Sau Insane, muốn quay lại đường chính thống: dùng **Restore** trong GUI (registry/service về cũ) + cài lại Store/Defender từ Windows Recovery nếu cần.

## ❓ FAQ

**Antivirus báo đỏ / SmartScreen cảnh báo?**
Script đụng vào registry và service nên một số antivirus có thể hiểu nhầm. Đây là mã nguồn PowerShell mở — đọc được từng dòng, không có file exe lạ. Chỉ tải từ repo GitHub chính thức này.

**Chạy báo lỗi ExecutionPolicy?**
File `.bat` đã chạy với `-ExecutionPolicy Bypass` **chỉ cho tiến trình đó** (không đổi cài đặt hệ thống của bạn). Đừng chạy `Set-ExecutionPolicy Unrestricted` toàn cục.

**Tôi chỉ muốn một phần nhỏ, không muốn cả preset?**
GUI có checkbox từng mục ở 4 tab — bỏ tick những gì không muốn. Chế độ CLI thì preset là trọn gói theo mức.

**Máy công ty / máy trường có nên dùng?**
Dùng **Safe** (hoặc không dùng). Extreme/Insane có thể xung đột chính sách IT và ứng dụng nội bộ (Teams công ty, VPN, máy in). Riêng tab Services đã ghi rõ hậu quả từng service để bạn tự cân nhắc.

**Windows 10 dùng được không?**
Mục tiêu là Windows 11 (một số tweak như taskbar End Task, Recall policy chỉ có trên Win11). Trên Windows 10 script vẫn chạy được phần lớn, nhưng không được kiểm chứng — hãy dùng Dry‑Run trước.

## 🧑‍💻 Dành cho người đóng góp

Cấu trúc repo:

```
Win11ExtremeDebloat/
├── Run-Win11Debloat.bat        # Double-click để chạy (khuyên dùng)
├── Win11Debloat.ps1            # Toàn bộ công cụ: GUI + CLI + 4 preset + backup/restore
├── tests/
│   └── Test-Win11Debloat.ps1   # Test parse, an toàn, override preset, Dry-Run smoke
├── .github/workflows/
│   └── syntax-check.yml        # CI: tự chạy test trên windows-latest mỗi push/PR
├── CHANGELOG.md
└── LICENSE                     # MIT
```

Muốn thêm tweak mới? Chỉ cần thêm **một dòng** vào bảng dữ liệu tương ứng ở đầu `Win11Debloat.ps1` (`$Script:AppxTweaks`, `$Script:RegistryTweaks`, `$Script:ServiceTweaks`, `$Script:ScheduledTaskTweaks`, `$Script:CommandTweaks`) kèm `MinLevel` và mô tả hậu quả, rồi chạy test. Pull request kèm kết quả Dry‑Run được ưu tiên review.

## 🇬🇧 English summary

**Win11 Extreme Debloat** is a WinUtil-style (tabbed GUI + checkboxes) PowerShell tool for Windows 11 that removes pre‑installed bloatware, disables telemetry/ads/Copilot/Recall, trims unnecessary services, and applies gaming-focused tweaks (HAGS, Game DVR off, mouse acceleration off, Ultimate Performance plan). Four presets — Safe, Balanced, Extreme (recommended daily-driver), Insane (naked/test machines only) — plus a Dry‑Run preview mode. Every real run first creates a System Restore Point and full registry/service backups so you can roll back with the built‑in **Restore** button. Windows PowerShell 5.1+, MIT licensed. Use at your own risk; the Insane preset intentionally disables Windows Update and Defender.

## 📄 Tuyên bố

Công cụ **không liên kết với Microsoft**. Các tên sản phẩm (Windows, Edge, Xbox...) thuộc về chủ sở hữu tương ứng. Bạn tự chịu trách nhiệm với máy của mình: hãy đọc Dry‑Run, giữ nguyên tick tạo Restore Point, và hiểu rõ preset Insane trước khi chạy.

Xem [CHANGELOG.md](CHANGELOG.md) để biết lịch sử thay đổi.
*Đây là 1 sản phẩm vibe code hoàn toàn bằng AI
