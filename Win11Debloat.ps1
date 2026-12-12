#Requires -Version 5.1
<#
.SYNOPSIS
    Win11 Extreme Debloat - cong cu debloat va toi uu Windows 11 cuc manh, kieu WinUtil (GUI + CLI).

.DESCRIPTION
    Go bo ung dung rac (Appx), tat telemetry/quang cao/Copilot/Recall, tat service thua,
    toi uu gaming (GPU scheduling, Game DVR, mouse accel, power plan) theo 4 preset:
    Safe < Balanced < Extreme < Insane.

    AN TOAN: truoc khi ap dung (khi khong phai Dry-Run), script tu tao System Restore Point,
    xuat backup registry (.reg), luu trang thai goc cua service va gia tri registry goc
    vao thu muc backups\<thoi gian>-<preset>\ de co the Restore lai.

    Cach de nhat: double-click Run-Win11Debloat.bat (tu xin quyen Admin, mo GUI).
    Chay nhanh 1 dong (khong can tai file, ghim theo tag v1.0.5): irm https://raw.githubusercontent.com/skibididomdomye123-ui/Win11ExtremeDebloat/v1.0.5/Win11Debloat.ps1 | iex
    CLI: .\Win11Debloat.ps1 -Preset Extreme -NoGui
         .\Win11Debloat.ps1 -Preset Extreme -NoGui -DryRun
         .\Win11Debloat.ps1 -Restore

.PARAMETER Preset
    Safe, Balanced, Extreme (mac dinh), Insane. Insane tat ca Windows Update/Defender/Store/Xbox
    va can xac nhan dac biet (-ForceInsane khi chay khong tuong tac).

.PARAMETER NoGui
    Chay che do dong lenh (khong hien GUI).

.PARAMETER DryRun
    Chi in ra se thay doi gi (WOULD ...), khong dung vao he thong, khong can quyen Admin.

.PARAMETER Restore
    Khoi phuc tu baseline goc (backup lan chay dau) neu co, khong thi tu backup gan nhat (hoac -BackupPath chi dinh).

.PARAMETER BackupPath
    Duong dan thu muc backup cu the khi dung -Restore.

.PARAMETER SkipRestorePoint
    Bo qua buoc tao System Restore Point (backup registry/service van duoc tao).

.PARAMETER ForceInsane
    Xac nhan chay preset Insane o che do khong tuong tac (CI/automation).

.PARAMETER SetDnsCloudflare
    Tuy chon: doi DNS sang Cloudflare 1.1.1.1 / 1.0.0.1 cho cac card mang vat ly dang dung.

.PARAMETER LibraryMode
    Chi nap dinh nghia ham + du lieu, khong chay main. Dung cho tests (dot-source).

.EXAMPLE
    .\Win11Debloat.ps1 -Preset Extreme -NoGui -DryRun
.EXAMPLE
    .\Win11Debloat.ps1 -Preset Insane -NoGui -ForceInsane

.NOTES
    Yeu cau: Windows 11, Windows PowerShell 5.1 (mac dinh tren Win11).
    Author: Win11ExtremeDebloat contributors - MIT License.
    Khuyen nghi: tao Restore Point thu cong truoc lan chay dau, va luon chay -DryRun truoc.
#>
[CmdletBinding()]
param(
    [ValidateSet('Safe', 'Balanced', 'Extreme', 'Insane')]
    [string]$Preset = 'Extreme',

    [switch]$NoGui,
    [switch]$DryRun,
    [switch]$Restore,
    [string]$BackupPath = '',
    [switch]$SkipRestorePoint,
    [switch]$ForceInsane,
    [switch]$SetDnsCloudflare,
    [switch]$LibraryMode
)

$Script:ScriptVersion = '1.0.5'
# Pang tham so cua SCRIPT ngay tai top-level. Luu y: $PSBoundParameters ben trong mot function la cua CHINH function do
# (luon rong), nen Invoke-SelfElevateIfNeeded truoc day lam mat het tham so khi mo lai cua so Admin (vd -Restore chi mo GUI).
$Script:BoundParams = $PSBoundParameters
$Script:PresetLevels = [ordered]@{
    Safe     = 1
    Balanced = 2
    Extreme  = 3
    Insane   = 4
}
$Script:IsDryRun = [bool]$DryRun
$Script:SkipRestorePointFlag = [bool]$SkipRestorePoint
$Script:DnsFlag = [bool]$SetDnsCloudflare
$Script:LogFile = $null
$Script:GuiLogCallback = $null
# Thu muc goc cua script. Khi chay qua irm | iex khong co file tren dia -> dung Desktop (backup se nam o Desktop\backups).
$Script:ScriptRootPath = if ($PSScriptRoot) { $PSScriptRoot } elseif ($PSCommandPath) { Split-Path -Parent $PSCommandPath } else { [Environment]::GetFolderPath('Desktop') }
# URL nguon de tu khoi dong lai khi chay qua irm | iex (khong co file .ps1 tren dia).
$Script:SourceUrl = 'https://raw.githubusercontent.com/skibididomdomye123-ui/Win11ExtremeDebloat/v1.0.5/Win11Debloat.ps1'

# Cac service KHONG BAO GIO duoc dung toi o bat ky preset nao (dung vao la Windows chet).
$Script:NeverDisableServices = @(
    'RpcSs', 'RpcEptMapper', 'DcomLaunch', 'PlugPlay', 'Power', 'EventLog',
    'CryptSvc', 'BrokerInfrastructure', 'SystemEventsBroker',
    'AppXSvc', 'StateRepository', 'TokenBroker', 'ClipSVC', 'KeyIso', 'VaultSvc', 'SamSs'
)

# Goi Appx luon duoc BAO VE (xoas nhung cai nay se vo ung dung cua ben thu ba / vo ca Start menu).
$Script:ProtectedAppxPatterns = @(
    '*VCLibs*', '*UI.Xaml*', '*NET.Native*', '*WebView2*', '*WindowsAppRuntime*',
    '*Client.CBS*', '*StartMenuExperienceHost*', '*ShellExperienceHost*',
    '*SearchHost*', '*TextInputHost*', '*WinUI*', '*PurchaseDialog*',
    '*Microsoft.UI.Xaml*', '*EdgeWebView*'
)

function Write-Log {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [ValidateSet('Info', 'Success', 'Warn', 'Error', 'Debug')]
        [string]$Level = 'Info'
    )
    $prefix = '[{0}] [{1}]' -f (Get-Date -Format 'HH:mm:ss'), $Level.ToUpper()
    $line = "$prefix $Message"
    switch ($Level) {
        'Error'   { Write-Host $line -ForegroundColor Red }
        'Warn'    { Write-Host $line -ForegroundColor Yellow }
        'Success' { Write-Host $line -ForegroundColor Green }
        'Debug'   { Write-Host $line -ForegroundColor DarkGray }
        default   { Write-Host $line }
    }
    if ($Script:LogFile) {
        try { Add-Content -Path $Script:LogFile -Value $line -Encoding UTF8 -ErrorAction Stop }
        catch { }
    }
    if ($Script:GuiLogCallback) {
        try { & $Script:GuiLogCallback $line } catch { }
    }
}

function Initialize-Logging {
    $desktop = [Environment]::GetFolderPath('Desktop')
    $name = 'Win11Debloat-Log-{0}.txt' -f (Get-Date -Format 'yyyyMMdd-HHmmss')
    $Script:LogFile = Join-Path $desktop $name
    try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
    Write-Log "Win11 Extreme Debloat v$($Script:ScriptVersion) - Preset=$Preset DryRun=$([bool]$DryRun) NoGui=$([bool]$NoGui)"
    Write-Log "Log file: $($Script:LogFile)"
}

function Test-IsAdmin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-InMemoryElevatedCommand {
    # Lenh chay lai trong cua so Admin khi script duoc nap qua irm | iex (khong co $PSCommandPath).
    # Kem theo tham so da bind (neu co) bang cach goi scriptblock tu URL - khong lam mat -Preset/-Restore o che do in-memory.
    $base = "& ([scriptblock]::Create([string](irm '$($Script:SourceUrl)')))"
    $suffix = ''
    $bound = $Script:BoundParams
    if ($bound) {
        foreach ($name in @('Preset', 'NoGui', 'Restore', 'BackupPath', 'SkipRestorePoint', 'ForceInsane', 'SetDnsCloudflare')) {
            # PSBoundParametersDictionary khong co .Contains() nhu Hashtable - phai dung ContainsKey
            if (-not $bound.ContainsKey($name)) { continue }
            $val = $bound[$name]
            if ($val -is [switch]) {
                if ($val.IsPresent) { $suffix += " -$name" }
            }
            elseif ($name -eq 'Preset') {
                $suffix += " -Preset '$val'"
            }
            elseif ($name -eq 'BackupPath') {
                $escaped = ([string]$val) -replace "'", "''"
                $suffix += " -BackupPath '$escaped'"
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($suffix)) {
        # Khong co tham so nao khac mac dinh: giu dang one-liner kinh dien irm | iex
        return "irm '$($Script:SourceUrl)' | iex"
    }
    return $base + $suffix
}

function Get-ElevatedFileArgumentList {
    # Dung $Script:BoundParams (tham so cua script o top-level), KHONG dung $PSBoundParameters cua function nay.
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', '"{0}"' -f $PSCommandPath)
    $bound = $Script:BoundParams
    if ($bound) {
        foreach ($key in $bound.Keys) {
            if ($key -eq 'LibraryMode') { continue }
            $val = $bound[$key]
            if ($val -is [switch]) {
                if ($val.IsPresent) { $argList += "-$key" }
            }
            else {
                $argList += "-$key"
                $argList += '"{0}"' -f $val
            }
        }
    }
    return $argList
}

function Invoke-SelfElevateIfNeeded {
    # Tra ve $true neu da launch tien trinh elevated moi (tien trinh hien tai nen thoat).
    if ($LibraryMode -or $Script:IsDryRun) { return $false }
    if (Test-IsAdmin) { return $false }
    if (-not $PSCommandPath) {
        # Dang chay in-memory qua irm | iex: khong co file de relaunch, nen mo PowerShell Admin va nap lai tu URL nguon.
        $psExeInMem = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $elevatedArgs = '-NoProfile -ExecutionPolicy Bypass -Command "' + (Get-InMemoryElevatedCommand) + '"'
        Write-Log 'Dang chay qua one-liner (irm | iex) nen chua co file .ps1 tren dia. Dang mo lai PowerShell Admin va nap lai tu URL nguon...' 'Warn'
        try {
            Start-Process -FilePath $psExeInMem -ArgumentList $elevatedArgs -Verb RunAs -ErrorAction Stop
            return $true
        }
        catch {
            Write-Log ("Khong mo duoc cua so Admin moi: {0}" -f $_.Exception.Message) 'Error'
            Write-Log 'Hay mo PowerShell bang quyen Admin roi chay lai lenh irm | iex, hoac tai file zip o muc Releases ve chay bang file .bat.' 'Warn'
            return $false
        }
    }
    $argList = @(Get-ElevatedFileArgumentList)
    Write-Log 'Script can quyen Admin - dang mo lai cua so PowerShell moi voi quyen Admin...' 'Warn'
    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    try {
        Start-Process -FilePath $psExe -ArgumentList ($argList -join ' ') -Verb RunAs -ErrorAction Stop
        return $true
    }
    catch {
        Write-Log ("Khong mo duoc cua so Admin moi: {0}" -f $_.Exception.Message) 'Error'
        return $false
    }
}

function Get-PresetLevel {
    param([string]$PresetName)
    if ($Script:PresetLevels.Contains($PresetName)) { return [int]$Script:PresetLevels[$PresetName] }
    throw "Preset khong hop le: $PresetName"
}

# =====================================================================
# DU LIEU: Appx can go. MinLevel: 1=Safe 2=Balanced 3=Extreme 4=Insane
# Pattern khop voi PackageFamilyName hoac DisplayName (provisioned).
# =====================================================================
$Script:AppxTweaks = @(
    @{ Pattern = '*Microsoft.BingNews*'; MinLevel = 1; Description = 'Bing News - tin tuc rao vat tren Start/lock screen' }
    @{ Pattern = '*Microsoft.BingWeather*'; MinLevel = 1; Description = 'Bing Weather - thoi tiet' }
    @{ Pattern = '*MicrosoftSolitaireCollection*'; MinLevel = 1; Description = 'Microsoft Solitaire Collection - game bai quang cao' }
    @{ Pattern = '*Clipchamp.Clipchamp*'; MinLevel = 1; Description = 'Clipchamp - trinh sua video Microsoft day cai' }
    @{ Pattern = '*SpotifyAB.SpotifyMusic*'; MinLevel = 1; Description = 'Spotify stub - ban cai san doi chay duoc qua trinh duyet, khong phai Spotify that' }
    @{ Pattern = '*BytedancePte.Ltd.TikTok*'; MinLevel = 1; Description = 'TikTok stub cai san (neu co)' }
    @{ Pattern = '*Disney*'; MinLevel = 1; Description = 'Disney+ stub cai san (neu co)' }
    @{ Pattern = '*Instagram*'; MinLevel = 1; Description = 'Instagram cai san (neu co)' }
    @{ Pattern = '*CandyCrushSaga*'; MinLevel = 1; Description = 'Candy Crush Saga cai san' }
    @{ Pattern = '*Microsoft.GetHelp*'; MinLevel = 1; Description = 'Get Help - ung dung tro giup tu dong' }
    @{ Pattern = '*Microsoft.WindowsFeedbackHub*'; MinLevel = 1; Description = 'Feedback Hub - gui phan hoi cho Microsoft' }
    @{ Pattern = '*Microsoft.People*'; MinLevel = 1; Description = 'People - danh ba da bi Microsoft khai tu' }
    @{ Pattern = '*Microsoft.SkypeApp*'; MinLevel = 1; Description = 'Skype (da ngung phat trien, thay bang Teams)' }
    @{ Pattern = '*Microsoft.Getstarted*'; MinLevel = 1; Description = 'Tips / Get Started - meo lan dau cai Windows' }

    @{ Pattern = '*MSTeams*'; MinLevel = 3; Description = 'Teams moi (MSTeams) cai san cung Windows - dung chung cho ca tai khoan cong ty/truong hoc lan ca nhan; bo tick muc nay trong GUI neu ban dung Teams cong ty' }
    @{ Pattern = '*549981C3F5F10*'; MinLevel = 2; Description = 'Cortana - tro ly ao da bi Microsoft khai tu phan lon' }
    @{ Pattern = '*Microsoft.XboxApp*'; MinLevel = 2; Description = 'Xbox App ban cu (legacy) - ban moi la Microsoft.GamingApp o preset Insane' }
    @{ Pattern = '*Microsoft.Todos*'; MinLevel = 2; Description = 'Microsoft To Do - ung dung ghi viec (cai lai duoc tu Store neu can)' }

    @{ Pattern = '*MicrosoftWindows.Client.WebExperience*'; MinLevel = 3; Description = 'Widgets Board - bang tin tuc/thoi tiet tren taskbar' }
    @{ Pattern = '*Microsoft.Copilot*'; MinLevel = 3; Description = 'Copilot app cai san cung Windows 11 moi' }
    @{ Pattern = '*Microsoft.OutlookForWindows*'; MinLevel = 3; Description = 'Outlook moi (Outlook for Windows) - cai lai tu Store neu dung mail cong ty bang Outlook nay' }
    @{ Pattern = '*Microsoft.PowerAutomateDesktop*'; MinLevel = 3; Description = 'Power Automate Desktop cai san - bo qua muc nay trong GUI neu ban dung automation' }
    @{ Pattern = '*Microsoft.DevHome*'; MinLevel = 3; Description = 'Dev Home - dashboard cho lap trinh vien (bo qua muc nay neu ban la dev)' }
    @{ Pattern = '*Microsoft.MixedReality.Portal*'; MinLevel = 3; Description = 'Mixed Reality Portal - khong dung neu khong co HOLOLENS/VR WMR' }
    @{ Pattern = '*Microsoft.WindowsMaps*'; MinLevel = 3; Description = 'Windows Maps - ban do da bi Microsoft khai tu' }
    @{ Pattern = '*Microsoft.Wallet*'; MinLevel = 3; Description = 'Microsoft Wallet - vi dang so' }
    @{ Pattern = '*Microsoft.OneConnect*'; MinLevel = 3; Description = 'Microsoft OneConnect - quan ly ket noi di dong' }

    @{ Pattern = '*Microsoft.GamingApp*'; MinLevel = 4; Description = '[INSANE] Xbox app moi - se mat PC Game Pass' }
    @{ Pattern = '*Microsoft.Xbox.TCUI*'; MinLevel = 4; Description = '[INSANE] Xbox TCUI - thanh phan giao dien Xbox/Paladium' }
    @{ Pattern = '*XboxSpeechToTextOverlay*'; MinLevel = 4; Description = '[INSANE] Xbox Speech-to-Text Overlay' }
    @{ Pattern = '*Microsoft.XboxIdentityProvider*'; MinLevel = 4; Description = '[INSANE] Xbox Identity Provider - dang nhap Xbox' }
    @{ Pattern = '*XboxGameOverlay*'; MinLevel = 4; Description = '[INSANE] Xbox Game Bar Overlay (ban cu XboxGameOverlay) - mat luon Game Bar' }
    @{ Pattern = '*XboxGamingOverlay*'; MinLevel = 4; Description = '[INSANE] Xbox Game Bar (XboxGamingOverlay - ban Win11 hien tai) - mat luon Game Bar' }
    @{ Pattern = '*Microsoft.WindowsStore*'; MinLevel = 4; Description = '[INSANE] Microsoft Store - khong cai duoc ung dung tu Store nua (can cai lai thu cong neu doi y)' }
    @{ Pattern = '*Microsoft.StorePurchaseApp*'; MinLevel = 4; Description = '[INSANE] Store Purchase App - xu ly thanh toan/mua ung dung trong Store' }
    @{ Pattern = '*Microsoft.Windows.Search*'; MinLevel = 4; Description = '[INSANE] Windows Search app - Start menu se khong tim kiem duoc ung dung' }
    @{ Pattern = '*Microsoft.MicrosoftEdge*'; MinLevel = 4; Description = '[INSANE] Microsoft Edge (provisioned) - WebView2 runtime van duoc BAO VE, khong bi xoa' }
)

# =====================================================================
# DU LIEU: Registry tweaks. Category: Privacy | Explorer | Gaming
# =====================================================================
$Script:RegistryTweaks = @(
    # ---- Explorer QoL (Safe) ----
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'HideFileExt'; Value = 0; Type = 'DWord'; MinLevel = 1; Category = 'Explorer'; Description = 'Hien thi duoi file (vd .txt, .exe) trong Explorer' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings'; Name = 'TaskbarEndTask'; Value = 1; Type = 'DWord'; MinLevel = 1; Category = 'Explorer'; Description = 'Cho phep End Task truc tiep tu menu chuot phai tren taskbar (Win11 22H2+, duoi nhanh TaskbarDeveloperSettings)' }
    @{ Path = 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32'; Name = '(Default)'; Value = ''; Type = 'String'; MinLevel = 1; Category = 'Explorer'; Description = 'Menu chuot phai Explorer kieu Windows 10 (bo menu rut gon cua Win11)' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'Start_TrackProgs'; Value = 0; Type = 'DWord'; MinLevel = 1; Category = 'Explorer'; Description = 'Dung theo doi ung dung hay chay trong Start menu' }

    # ---- Privacy / quang cao (Balanced+) ----
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name = 'AllowTelemetry'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Privacy'; Description = 'Tat telemetry - muc gui du lieu chan doan thap nhat (AllowTelemetry=0; tren ban Home Windows co the bo qua muc 0)' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo'; Name = 'Enabled'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Privacy'; Description = 'Tat Advertising ID - dung theo doi quang cao ca nhan hoa' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy'; Name = 'TailoredExperiencesWithDiagnosticDataEnabled'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Privacy'; Description = 'Tat trai nghiem ca nhan hoa dua tren du lieu chan doan' }
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'EnableActivityFeed'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Privacy'; Description = 'Tat Activity Feed (dong thoi gian hoat dong)' }
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'PublishUserActivities'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Privacy'; Description = 'Khong dang hoat dong nguoi dung len may chu Microsoft' }
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'UploadUserActivities'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Privacy'; Description = 'Khong tai len du lieu hoat dong' }
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot'; Name = 'TurnOffWindowsCopilot'; Value = 1; Type = 'DWord'; MinLevel = 2; Category = 'Privacy'; Description = 'Tat Windows Copilot bang policy' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'; Name = 'BingSearchEnabled'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Privacy'; Description = 'Tat tim kiem Bing trong Start menu (chi tim trong may)' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'SilentInstalledAppsEnabled'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Privacy'; Description = 'Khong cho phep tu dong cai ung dung goi y' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'SubscribedContent-310093Enabled'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Privacy'; Description = 'Tat noi dung goi y/thanh phan cai san trong Windows' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'SubscribedContent-338388Enabled'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Privacy'; Description = 'Tat bao goi y tren man hinh khoa' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'RotatingLockScreenEnabled'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Privacy'; Description = 'Tat man hinh khoa xoay vong quang cao (lock screen ads)' }
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Name = 'DisableWindowsConsumerFeatures'; Value = 1; Type = 'DWord'; MinLevel = 2; Category = 'Privacy'; Description = 'Tat tinh nang tieu dung tu dong cai ung dung goi y' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'ShowSyncProviderNotifications'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Explorer'; Description = 'Tat thong bao goi y tu ung dung dong bo (OneDrive...)' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'TaskbarMn'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Explorer'; Description = 'Tat nut Chat/Teams tren taskbar' }
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name = 'AllowCortana'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Privacy'; Description = 'Tat Cortana bang policy' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'Start_IrisRecommendations'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Explorer'; Description = 'Tat goi y ung dung/tai lieu trong Start menu' }

    # ---- Privacy sau (Extreme) ----
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; Name = 'DisableAIDataAnalysis'; Value = 1; Type = 'DWord'; MinLevel = 3; Category = 'Privacy'; Description = 'Tat phan tich du lieu AI - vo hieu hoa Recall chup man hinh (Win11 24H2)' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings'; Name = 'IsDynamicSearchBoxEnabled'; Value = 0; Type = 'DWord'; MinLevel = 3; Category = 'Privacy'; Description = 'Tat noi bat tim kiem (search highlights) trong hop tim kiem' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'TaskbarDa'; Value = 0; Type = 'DWord'; MinLevel = 3; Category = 'Explorer'; Description = 'Tat nut Widgets tren taskbar' }

    # ---- Gaming & hieu nang giao dien ----
    @{ Path = 'HKCU:\Control Panel\Desktop'; Name = 'MenuShowDelay'; Value = '0'; Type = 'String'; MinLevel = 2; Category = 'Gaming'; Description = 'Menu chuot hien ngay lap tuc (MenuShowDelay=0)' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize'; Name = 'StartupDelayInMS'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Explorer'; Description = 'Tat tri hoan khoi dong ung dung khi dang nhap' }
    @{ Path = 'HKCU:\Control Panel\Mouse'; Name = 'MouseSpeed'; Value = '0'; Type = 'String'; MinLevel = 2; Category = 'Gaming'; Description = 'Tat tang toc chuot (Enhance pointer precision) - chuan cho FPS (Windows dung kieu String cho cac gia tri nay)' }
    @{ Path = 'HKCU:\Control Panel\Mouse'; Name = 'MouseThreshold1'; Value = '0'; Type = 'String'; MinLevel = 2; Category = 'Gaming'; Description = 'Tat tang toc chuot (Threshold1)' }
    @{ Path = 'HKCU:\Control Panel\Mouse'; Name = 'MouseThreshold2'; Value = '0'; Type = 'String'; MinLevel = 2; Category = 'Gaming'; Description = 'Tat tang toc chuot (Threshold2)' }
    @{ Path = 'HKCU:\System\GameConfigStore'; Name = 'GameDVR_Enabled'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Gaming'; Description = 'Tat Game DVR ghi hinh nen (giai phong tai GPU/CPU khi choi game)' }
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR'; Name = 'AllowGameDVR'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Gaming'; Description = 'Chan Game DVR bang policy' }
    @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'; Name = 'HwSchMode'; Value = 2; Type = 'DWord'; MinLevel = 2; Category = 'Gaming'; Description = 'Bat Hardware-Accelerated GPU Scheduling (HAGS) - can reboot' }
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name = 'SystemResponsiveness'; Value = 0; Type = 'DWord'; MinLevel = 2; Category = 'Gaming'; Description = 'SystemResponsiveness=0 - uu tien CPU cho game thay vi tien trinh nen' }
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name = 'NetworkThrottlingIndex'; Value = '0xFFFFFFFF'; Type = 'DWord'; MinLevel = 3; Category = 'Gaming'; Description = 'Go gioi han bang thong mang cho tien trinh khong phai media (NetworkThrottlingIndex)' }
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Name = 'GPU Priority'; Value = 8; Type = 'DWord'; MinLevel = 3; Category = 'Gaming'; Description = 'Nang muc uu tien GPU cho task Games (Windows dung kieu DWORD)' }
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Name = 'Scheduling Category'; Value = 'High'; Type = 'String'; MinLevel = 3; Category = 'Gaming'; Description = 'Dat lich task Games muc High' }
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Name = 'Priority'; Value = 6; Type = 'DWord'; MinLevel = 3; Category = 'Gaming'; Description = 'Nang muc uu tien CPU cho task Games' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'; Name = 'VisualFXSetting'; Value = 2; Type = 'DWord'; MinLevel = 3; Category = 'Explorer'; Description = '[EXTREME] Hieu ung hinh anh: Best performance (tat animation trong suot)' }
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; Name = 'EnableTransparency'; Value = 0; Type = 'DWord'; MinLevel = 3; Category = 'Explorer'; Description = '[EXTREME] Tat hieu ung trong suot (transparency) taskbar/Start' }
    @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling'; Name = 'PowerThrottlingOff'; Value = 1; Type = 'DWord'; MinLevel = 3; Category = 'Gaming'; Description = 'Tat Power Throttling - khong giam hieu nang tien trinh nen/game' }
    @{ Path = 'HKCU:\Control Panel\Desktop'; Name = 'ForegroundLockTimeout'; Value = 0; Type = 'DWord'; MinLevel = 3; Category = 'Gaming'; Description = 'Giam do tre khi focus cua so (giuoc hoi khi chuyen cua so)' }
)

# =====================================================================
# DU LIEU: Services. Trung ten o nhieu muc = preset cao hon ghi de.
# =====================================================================
$Script:ServiceTweaks = @(
    # Balanced (2)
    @{ Name = 'DiagTrack'; StartupType = 'Disabled'; MinLevel = 2; Description = 'Connected User Experiences and Telemetry - gui du lieu chuan doan' }
    @{ Name = 'dmwappushservice'; StartupType = 'Disabled'; MinLevel = 2; Description = 'Device Management Wireless Application Protocol (WAP) Push - khong can thiet' }
    @{ Name = 'MapsBroker'; StartupType = 'Disabled'; MinLevel = 2; Description = 'Downloaded Maps Manager - tai ban do du phong' }
    @{ Name = 'RetailDemo'; StartupType = 'Disabled'; MinLevel = 2; Description = 'Retail Demo - che do may trung bay o cua hang' }
    @{ Name = 'LFsvc'; StartupType = 'Manual'; MinLevel = 2; Description = 'Geolocation Service - dat Manual (ung dung can dinh vi van goi duoc)' }

    # Extreme (3)
    @{ Name = 'SysMain'; StartupType = 'Disabled'; MinLevel = 3; Description = 'SysMain (Superfetch) - vo ich tren SSD, gay chay dia ngam' }
    @{ Name = 'WSearch'; StartupType = 'Disabled'; MinLevel = 3; Description = '[EXTREME] Windows Search Indexer - tim kiem trong Explorer cham hon nhung may nhe di dang ke. Bo muc nay trong GUI neu ban tim file nhieu' }
    @{ Name = 'Fax'; StartupType = 'Disabled'; MinLevel = 3; Description = 'Fax - thoi fax roi' }
    @{ Name = 'RemoteRegistry'; StartupType = 'Disabled'; MinLevel = 3; Description = 'Remote Registry - chan truy cap registry tu xa' }
    @{ Name = 'WMPNetworkSvc'; StartupType = 'Disabled'; MinLevel = 3; Description = 'Windows Media Player Network Sharing Service (neu co)' }
    @{ Name = 'RemoteAccess'; StartupType = 'Disabled'; MinLevel = 3; Description = 'Routing and Remote Access - dich vu mang doanh nghiep, may ca nhan khong can' }
    @{ Name = 'Spooler'; StartupType = 'Manual'; MinLevel = 3; Description = 'Print Spooler - dat Manual (may in van chay khi can, khoi chay nen luon luc)' }
    @{ Name = 'BITS'; StartupType = 'Manual'; MinLevel = 3; Description = 'Background Intelligent Transfer Service - Manual (Windows Update van dung duoc khi can)' }
    @{ Name = 'DoSvc'; StartupType = 'Manual'; MinLevel = 3; Description = 'Delivery Optimization - ngung tai len chia se bang thong cho may khac (P2P update)' }
    @{ Name = 'WerSvc'; StartupType = 'Manual'; MinLevel = 3; Description = 'Windows Error Reporting Service - Manual' }
    @{ Name = 'WinRM'; StartupType = 'Manual'; MinLevel = 3; Description = 'Windows Remote Management - Manual, khong mo cong quan ly tu xa mac dinh' }
    @{ Name = 'CDPSvc'; StartupType = 'Manual'; MinLevel = 3; Description = 'Connected Devices Platform - Manual ( co the mat Clipboard dong bo dam may)' }

    # Insane (4) - ghi de muc Extreme
    @{ Name = 'Spooler'; StartupType = 'Disabled'; MinLevel = 4; Description = '[INSANE] Print Spooler - TAT HAN, se khong in duoc' }
    @{ Name = 'BITS'; StartupType = 'Disabled'; MinLevel = 4; Description = '[INSANE] BITS - TAT HAN, Windows Update va nhieu tai nen se hong' }
    @{ Name = 'wuauserv'; StartupType = 'Disabled'; MinLevel = 4; Description = '[INSANE] Windows Update - TAT HAN, khong con cap nhat Windows' }
    @{ Name = 'UsoSvc'; StartupType = 'Disabled'; MinLevel = 4; Description = '[INSANE] Update Orchestrator Service - TAT HAN, chan cap nhat tu dong' }
    @{ Name = 'XblAuthManager'; StartupType = 'Disabled'; MinLevel = 4; Description = '[INSANE] Xbox Live Auth Manager - mat dang nhap Xbox/Game Pass' }
    @{ Name = 'XblGameSave'; StartupType = 'Disabled'; MinLevel = 4; Description = '[INSANE] Xbox Live Game Save - mat luu game Xbox tren dam may' }
    @{ Name = 'XboxNetApiSvc'; StartupType = 'Disabled'; MinLevel = 4; Description = '[INSANE] Xbox Live Networking Service' }
    @{ Name = 'XboxGipSvc'; StartupType = 'Disabled'; MinLevel = 4; Description = '[INSANE] Xbox Accessory Management Service' }
    @{ Name = 'WinDefend'; StartupType = 'Disabled'; MinLevel = 4; Description = '[INSANE] Windows Defender Antivirus - TAT HAN (can tat Tamper Protection truoc, xem README)' }
    @{ Name = 'WdNisSvc'; StartupType = 'Disabled'; MinLevel = 4; Description = '[INSANE] Windows Defender Network Inspection Service' }
)

# =====================================================================
# DU LIEU: Scheduled tasks telemetry (Extreme)
# =====================================================================
$Script:ScheduledTaskTweaks = @(
    @{ TaskPath = '\Microsoft\Windows\Application Experience\'; TaskName = 'Microsoft Compatibility Appraiser'; MinLevel = 3; Description = 'Compatibility Appraiser - thu thap du lieu tuong thich nang cap len Microsoft' }
    @{ TaskPath = '\Microsoft\Windows\Application Experience\'; TaskName = 'DmClient'; MinLevel = 3; Description = 'Device Metadata Retrieval Client (DmClient)' }
    @{ TaskPath = '\Microsoft\Windows\Customer Experience Improvement Program\'; TaskName = 'Consolidator'; MinLevel = 3; Description = 'CEIP Consolidator - gui du lieu chuong trinh cai thien trai nghiem' }
    @{ TaskPath = '\Microsoft\Windows\Customer Experience Improvement Program\'; TaskName = 'ProgramDataUpdater'; MinLevel = 3; Description = 'CEIP Program Data Updater' }
)

# =====================================================================
# DU LIEU: lenh he thong dac biet (power plan, fsutil, Insane extras)
# =====================================================================
$Script:CommandTweaks = @(
    @{ Id = 'UltimatePerformance'; MinLevel = 1; Category = 'Gaming'; Description = 'Kich hoat goi nguon Ultimate Performance (powercfg)' }
    @{ Id = 'DisableLastAccess'; MinLevel = 2; Category = 'Gaming'; Description = 'Tat NTFS Last Access Time - giam ghi dia khong can thiet (fsutil)' }
    @{ Id = 'DisableDynamicTick'; MinLevel = 4; Category = 'Gaming'; Description = '[INSANE] Tat dynamic tick bang bcdedit - hoan tac: bcdedit /deletevalue disabledynamictick' }
    @{ Id = 'OneDriveUninstall'; MinLevel = 4; Category = 'Privacy'; Description = '[INSANE] Go OneDrive khoi may (OneDriveSetup.exe /uninstall)' }
    @{ Id = 'DefenderOff'; MinLevel = 4; Category = 'Privacy'; Description = '[INSANE] Tat realtime monitoring cua Defender (can tat Tamper Protection truoc)' }
)

function Test-IsProtectedAppx {
    param(
        [string]$FamilyName = '',
        [string]$DisplayName = '',
        [string]$PackageName = ''
    )
    foreach ($pattern in $Script:ProtectedAppxPatterns) {
        if (($FamilyName -like $pattern) -or ($DisplayName -like $pattern) -or ($PackageName -like $pattern)) {
            return $true
        }
    }
    return $false
}

function Resolve-PresetSelection {
    param([string]$PresetName)
    $level = Get-PresetLevel -PresetName $PresetName

    $appx = @($Script:AppxTweaks | Where-Object { $_.MinLevel -le $level })

    # Registry: trung Path+Name -> muc cao nhat thang
    $regGroups = @($Script:RegistryTweaks | Where-Object { $_.MinLevel -le $level } |
        Group-Object -Property { "$($_.Path)|$($_.Name)" })
    $registry = @()
    foreach ($g in $regGroups) {
        $registry += ($g.Group | Sort-Object -Property MinLevel -Descending | Select-Object -First 1)
    }

    # Services: trung Name -> muc cao nhat thang (vd Spooler Extreme=Manual, Insane=Disabled)
    $svcGroups = @($Script:ServiceTweaks | Where-Object { $_.MinLevel -le $level } |
        Group-Object -Property { $_.Name })
    $services = @()
    foreach ($g in $svcGroups) {
        $services += ($g.Group | Sort-Object -Property MinLevel -Descending | Select-Object -First 1)
    }

    $tasks = @($Script:ScheduledTaskTweaks | Where-Object { $_.MinLevel -le $level })
    $commands = @($Script:CommandTweaks | Where-Object { $_.MinLevel -le $level })

    return @{
        Appx = $appx
        Registry = @($registry | Sort-Object -Property Path, Name)
        Services = @($services | Sort-Object -Property Name)
        ScheduledTasks = $tasks
        Commands = $commands
    }
}

function Read-JsonArrayFile {
    # Doc file JSON cua backup ve thanh MOT MANG dung tren PowerShell 5.1.
    # Loi cu: @(Get-Content -Raw | ConvertFrom-Json) gom JSON array thanh 1 phan tu duy nhat
    # (Object[] di qua pipeline nhu 1 object) -> 2 service A,B bi doc thanh 1 service ten "A B",
    # Restore khong khoi phuc duoc. Tach 2 buoc (gan truoc, @() sau) moi dung - da kiem chung thuc nghiem.
    param([string]$Path)
    if (-not (Test-Path -Path $Path)) { return }
    $raw = [string](Get-Content -Path $Path -Raw -Encoding UTF8)
    if ([string]::IsNullOrWhiteSpace($raw)) { return }
    $parsed = $raw | ConvertFrom-Json
    if ($null -eq $parsed) { return }
    $items = @($parsed)
    return $items
}

function ConvertTo-RegistryValue {
    param($Value, [string]$Type)
    if ($Type -eq 'DWord' -and $Value -is [string] -and $Value.StartsWith('0x')) {
        $u = [Convert]::ToUInt32($Value.Substring(2), 16)
        # BitConverter: ep kieu bit-thuan, khong bao gio Overflow (khac [int32]$u voi UInt32 lon)
        return [BitConverter]::ToInt32([BitConverter]::GetBytes($u), 0)
    }
    if ($Type -eq 'DWord') {
        # Dung Int64 trung gian: chiu duoc ca "-1" (DWORD 0xFFFFFFFF doc len dang Int32)
        # lan "4294967295" (dang thap phan khong dau). [int] truc tiep se OverflowException o truong hop sau,
        # con [uint32] truc tiep se OverflowException o truong hop dau - ca hai deu da kiem chung.
        $longValue = [long]$Value
        if ($longValue -ge [int]::MinValue -and $longValue -le [int]::MaxValue) {
            return [int]$longValue
        }
        if ($longValue -gt [int]::MaxValue -and $longValue -le [uint32]::MaxValue) {
            return [BitConverter]::ToInt32([BitConverter]::GetBytes([uint32]$longValue), 0)
        }
        throw "Gia tri DWORD ngoai pham vi Int32/UInt32: $Value"
    }
    if ($Type -eq 'QWord') {
        try { return [uint64]$Value } catch { return [long]$Value }
    }
    if ($Type -eq 'Binary') { return $Value }
    if ($Type -eq 'MultiString') { return @($Value | ForEach-Object { [string]$_ }) }
    return [string]$Value
}

function Set-RegistryValueSafe {
    param([string]$Path, [string]$Name, $Value, [string]$Type)
    if (-not (Test-Path -Path $Path)) {
        New-Item -Path $Path -Force | Out-Null
    }
    $converted = ConvertTo-RegistryValue -Value $Value -Type $Type
    # New-ItemProperty -Force ghi de va dat dung kieu du lieu. Name '(Default)' duoc xu ly dac biet.
    New-ItemProperty -Path $Path -Name $Name -Value $converted -PropertyType $Type -Force -ErrorAction Stop | Out-Null
}

function ConvertTo-NativeRegistryPath {
    param([string]$Path)
    return ($Path -replace '^HKLM:\\', 'HKLM\' -replace '^HKCU:\\', 'HKCU\')
}

function Remove-RegistryValueSafe {
    param(
        [string]$Path,
        [string]$Name,
        [bool]$KeyExisted = $false
    )
    if (-not (Test-Path -Path $Path)) { return }
    if ($Name -ieq '(Default)') {
        # Remove-ItemProperty KHONG xoa duoc gia tri mac dinh (da kiem chung: bao "Property does not exist"
        # du gia tri ton tai) -> phai xu ly rieng:
        if (-not $KeyExisted) {
            # Key do tweak tao ra (vd InprocServer32): xoa gia tri mac dinh truoc,
            # roi chi xoa ca key neu key da rong (giu lai key neu reg-import vua khoi phuc value khac, vd backup cu).
            $nativePath2 = ConvertTo-NativeRegistryPath -Path $Path
            & reg.exe delete $nativePath2 /ve /f | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "reg delete /ve that bai (exit $LASTEXITCODE) cho $Path" }
            $itemNow = Get-Item -Path $Path -ErrorAction SilentlyContinue
            if ($itemNow -and $itemNow.SubKeyCount -eq 0 -and $itemNow.ValueCount -eq 0) {
                Remove-Item -Path $Path -Recurse -Force -ErrorAction Stop
            }
        }
        else {
            # Key da co san tu truoc, chi chua co gia tri mac dinh: xoa rieng default bang reg.exe /ve, giu nguyen key + value khac.
            $nativePath = ConvertTo-NativeRegistryPath -Path $Path
            & reg.exe delete $nativePath /ve /f | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "reg delete /ve that bai (exit $LASTEXITCODE) cho $Path" }
        }
        return
    }
    $exists = Get-ItemProperty -Path $Path -ErrorAction SilentlyContinue
    if ($null -ne $exists -and ($exists.PSObject.Properties.Name -contains $Name)) {
        Remove-ItemProperty -Path $Path -Name $Name -ErrorAction Stop
    }
}

function Get-BackupRoot {
    $candidates = @(
        (Join-Path $Script:ScriptRootPath 'backups'),
        (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Win11Debloat-Backups')
    )
    foreach ($cand in $candidates) {
        try {
            if (-not (Test-Path -Path $cand)) { New-Item -ItemType Directory -Path $cand -Force | Out-Null }
            $probe = Join-Path $cand '.write-test'
            New-Item -ItemType File -Path $probe -Force | Out-Null
            Remove-Item -Path $probe -Force -ErrorAction Stop
            return $cand
        }
        catch { continue }
    }
    throw 'Khong tim duoc thu muc chua backup kha dung (thu muc script va Desktop deu khong ghi duoc).'
}

function Get-LatestBackup {
    param([string]$Root = '')
    if (-not $Root) {
        try { $Root = Get-BackupRoot } catch { return $null }
    }
    $dirs = @(Get-ChildItem -Path $Root -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName 'manifest.json') } |
        Sort-Object -Property LastWriteTime -Descending)
    if ($dirs.Count -gt 0) { return $dirs[0].FullName }
    return $null
}

function New-RestorePoint {
    param([string]$PresetName)
    $desc = 'Win11Debloat-{0}-{1}' -f $PresetName, (Get-Date -Format 'yyyy-MM-dd HHmmss')
    # Windows mac dinh chi tao 1 Restore Point moi 24h (SystemRestorePointCreationFrequency=1440 phut):
    # Checkpoint-Computer co the ket thuc "thanh cong" nhung bi bo qua khong tao moi -> phai xac minh co diem moi that.
    $beforeSeq = -1
    try {
        $beforeList = @(Get-ComputerRestorePoint -ErrorAction Stop)
        if ($beforeList.Count -gt 0) { $beforeSeq = [int](($beforeList | Measure-Object -Property SequenceNumber -Maximum).Maximum) }
    }
    catch { }
    Write-Log "Dang tao System Restore Point: $desc"
    try {
        Checkpoint-Computer -Description $desc -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
    }
    catch {
        Write-Log ("KHONG tao duoc Restore Point: {0}" -f $_.Exception.Message) 'Error'
        Write-Log 'Co the System Protection dang tat. Bat thu cong: vao System Properties > System Protection > bat o dia C: roi chay lai. Script van tiep tuc voi backup registry/service ben duoi - nhung hay CAN NHAC truoc khi chay that.' 'Warn'
        return
    }
    $created = $false
    try {
        $afterList = @(Get-ComputerRestorePoint -ErrorAction Stop)
        $newPoints = @($afterList | Where-Object { [int]$_.SequenceNumber -gt $beforeSeq })
        if ($newPoints.Count -gt 0) { $created = $true }
    }
    catch { }
    if ($created) {
        Write-Log 'Da tao Restore Point thanh cong (da xac minh co diem khoi phuc moi).' 'Success'
    }
    else {
        Write-Log 'Windows KHONG tao Restore Point moi (thu bang vi gioi han mac dinh 1 diem/24h). Backup registry/service ben duoi van duoc luu; neu can diem khoi phuc tuyet doi hay tao thu cong bang rstrui.exe truoc khi chay that.' 'Warn'
    }
}

function Get-ScheduledTaskStateRecord {
    param([string]$TaskPath, [string]$TaskName)
    try {
        $t = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction Stop
        return @{ TaskPath = $TaskPath; TaskName = $TaskName; Existed = $true; State = [string]$t.State }
    }
    catch {
        return @{ TaskPath = $TaskPath; TaskName = $TaskName; Existed = $false; State = $null }
    }
}

function Restore-ScheduledTaskStates {
    param([array]$Records)
    foreach ($rec in $Records) {
        if (-not $rec.Existed) { continue }
        $full = "$($rec.TaskPath)$($rec.TaskName)"
        if ($Script:IsDryRun) {
            Write-Log "WOULD RESTORE TASK $full State=$($rec.State)"
            continue
        }
        try {
            $t = Get-ScheduledTask -TaskPath $rec.TaskPath -TaskName $rec.TaskName -ErrorAction Stop
            if ([string]$rec.State -ieq 'Disabled') {
                Disable-ScheduledTask -InputObject $t -Confirm:$false -ErrorAction Stop | Out-Null
            }
            elseif ([string]$rec.State -ieq 'Hidden') {
                # State Hidden vua an vua chay - khong dung Enable de tranh lam lo task dang bi an
                Write-Log "Task dang Hidden, giu nguyen khong Enable: $full" 'Info'
            }
            else {
                Enable-ScheduledTask -InputObject $t -Confirm:$false -ErrorAction Stop | Out-Null
            }
            Write-Log "Da khoi phuc scheduled task: $full ($($rec.State))" 'Success'
        }
        catch { Write-Log ("Khoi phuc scheduled task that bai {0}: {1}" -f $full, $_.Exception.Message) 'Warn' }
    }
}

function Get-ActivePowerSchemeGuid {
    try {
        $out = & powercfg.exe /getactivescheme 2>&1
        if ($LASTEXITCODE -ne 0) { return $null }
        $m = [regex]::Match(($out | Out-String), '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')
        if ($m.Success) { return $m.Value }
    }
    catch { }
    return $null
}

function Restore-PowerScheme {
    param([string]$Guid)
    if ([string]::IsNullOrWhiteSpace($Guid)) {
        Write-Log 'Backup khong co GUID power scheme goc - bo qua khoi phuc power plan.' 'Debug'
        return
    }
    if ($Script:IsDryRun) {
        Write-Log "WOULD SETACTIVE power scheme: $Guid"
        return
    }
    try {
        & powercfg.exe /setactive $Guid | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "powercfg /setactive tra exit code $LASTEXITCODE" }
        Write-Log "Da khoi phuc power scheme goc: $Guid" 'Success'
    }
    catch { Write-Log ("Khoi phuc power scheme that bai: {0}" -f $_.Exception.Message) 'Warn' }
}

function Get-DisableLastAccessValue {
    try {
        $out = & fsutil.exe behavior query disablelastaccess 2>&1
        if ($LASTEXITCODE -ne 0) { return $null }
        $m = [regex]::Match(($out | Out-String), '=\s*(\d+)')
        if ($m.Success) { return [int]$m.Groups[1].Value }
    }
    catch { }
    return $null
}

function Restore-DisableLastAccessValue {
    param($Value)
    if ($null -eq $Value) {
        Write-Log 'Backup khong co gia tri disablelastaccess goc - bo qua.' 'Debug'
        return
    }
    if ($Script:IsDryRun) {
        Write-Log "WOULD RUN: fsutil behavior set disablelastaccess $Value"
        return
    }
    try {
        $o = & fsutil.exe behavior set disablelastaccess ([int]$Value) 2>&1
        if ($LASTEXITCODE -ne 0) { throw "fsutil tra exit code $LASTEXITCODE : $($o | Out-String)" }
        Write-Log "Da khoi phuc disablelastaccess = $Value" 'Success'
    }
    catch { Write-Log ("Khoi phuc fsutil that bai: {0}" -f $_.Exception.Message) 'Warn' }
}

function Get-DynamicTickState {
    try {
        $out = & bcdedit.exe /enum 2>&1
        if ($LASTEXITCODE -ne 0) { return @{ Present = $false; Value = $null; Queried = $false } }
        $m = [regex]::Match(($out | Out-String), 'disabledynamictick\s+(\S+)')
        if ($m.Success) { return @{ Present = $true; Value = [string]$m.Groups[1].Value; Queried = $true } }
        return @{ Present = $false; Value = $null; Queried = $true }
    }
    catch { return @{ Present = $false; Value = $null; Queried = $false } }
}

function Restore-DynamicTickState {
    param([hashtable]$State)
    if (-not $State.Queried) {
        Write-Log 'Khong doc duoc bcdedit luc backup - bo qua khoi phuc dynamic tick.' 'Warn'
        return
    }
    if ($Script:IsDryRun) {
        if ($State.Present) { Write-Log "WOULD RUN: bcdedit /set disabledynamictick $($State.Value)" }
        else { Write-Log 'WOULD RUN: bcdedit /deletevalue disabledynamictick' }
        return
    }
    try {
        if ($State.Present) {
            & bcdedit.exe /set disabledynamictick ([string]$State.Value) | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "bcdedit tra exit code $LASTEXITCODE" }
            Write-Log "Da khoi phuc disabledynamictick = $($State.Value)" 'Success'
        }
        else {
            & bcdedit.exe /deletevalue disabledynamictick | Out-Null
            if ($LASTEXITCODE -eq 0) {
                Write-Log 'Da xoa disabledynamictick (ve mac dinh Windows).' 'Success'
            }
            else {
                Write-Log 'Xoa disabledynamictick khong duoc/exit code khac 0 - co the gia tri da khong ton tai.' 'Debug'
            }
        }
    }
    catch { Write-Log ("Khoi phuc dynamic tick that bai: {0}" -f $_.Exception.Message) 'Warn' }
}

function Test-HasBaselineBackup {
    param([string]$Root)
    $dirs = @(Get-ChildItem -Path $Root -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path (Join-Path $_.FullName 'manifest.json') })
    foreach ($d in $dirs) {
        try {
            $m = Get-Content -Path (Join-Path $d.FullName 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($m.IsBaseline -eq $true) { return $true }
        }
        catch { }
    }
    return $false
}

function Get-DefaultRestoreBackup {
    # Mac dinh Restore ve BASELINE goc (backup lan chay dau tien) neu co, de viec Apply nhieu lan
    # khong lam backup moi nhat chua trang thai da bi sua. Khong co baseline thi lay backup moi nhat.
    param([string]$Root = '')
    if (-not $Root) {
        try { $Root = Get-BackupRoot } catch { return $null }
    }
    $dirs = @(Get-ChildItem -Path $Root -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName 'manifest.json') } |
        Sort-Object -Property LastWriteTime)
    foreach ($d in $dirs) {
        try {
            $m = Get-Content -Path (Join-Path $d.FullName 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($m.IsBaseline -eq $true) { return $d.FullName }
        }
        catch { }
    }
    return (Get-LatestBackup -Root $Root)
}

function New-BackupSet {
    param(
        [hashtable]$Selection,
        [string]$PresetName
    )
    if ($Script:IsDryRun) { return $null }
    $root = Get-BackupRoot
    # Backup LAN DAU tien la BASELINE goc. Neu chay Apply nhieu lan, backup moi nhat se chua trang thai
    # da bi sua o lan truoc -> Restore mac dinh phai tro ve baseline, khong phai backup moi nhat.
    $isBaseline = -not (Test-HasBaselineBackup -Root $root)
    $folderName = '{0}-{1}' -f (Get-Date -Format 'yyyyMMdd-HHmmssfff'), $PresetName
    $dir = Join-Path $root $folderName
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    Write-Log "Tao thu muc backup: $dir"

    $manifest = [ordered]@{
        Tool = 'Win11ExtremeDebloat'
        Version = $Script:ScriptVersion
        Preset = $PresetName
        CreatedAt = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
        ComputerName = $env:COMPUTERNAME
        UserName = $env:USERNAME
        DryRun = $false
        IsBaseline = $isBaseline
    }
    $manifest | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $dir 'manifest.json') -Encoding UTF8
    if ($isBaseline) {
        Write-Log 'Day la backup dau tien (baseline). Restore mac dinh se hop nhat moi backup, moi muc lay trang thai goc som nhat.' 'Success'
    }
    else {
        Write-Log 'Da co backup dau tien tu truoc. Backup lan nay dung de undo rieng lan chay nay (-Restore -BackupPath <thu-muc>); Restore mac dinh hop nhat moi backup ve trang thai goc som nhat tung muc.' 'Warn'
    }

    # --- Luu gia tri registry goc + export .reg theo tung Path ---
    $regOriginal = @()
    $distinctPaths = @($Selection.Registry | ForEach-Object { $_.Path } | Select-Object -Unique)
    foreach ($p in $distinctPaths) {
        $regNative = $p -replace '^HKLM:\\', 'HKLM\' -replace '^HKCU:\\', 'HKCU\'
        $fileName = (($regNative -replace '[^A-Za-z0-9]', '_').Trim('_')) + '.reg'
        try {
            $lines = & reg.exe export $regNative (Join-Path $dir $fileName) /y 2>&1
            if ($LASTEXITCODE -ne 0) { Write-Log "Reg export that bai (path co the chua ton tai): $p" 'Debug' }
        }
        catch { Write-Log ("Reg export loi {0}: {1}" -f $p, $_.Exception.Message) 'Debug' }
    }
    $seenReg = @{}
    foreach ($entry in $Selection.Registry) {
        $key = "$($entry.Path)|$($entry.Name)"
        if ($seenReg.ContainsKey($key)) { continue }
        $seenReg[$key] = $true
        $rec = @{ Path = $entry.Path; Name = $entry.Name; Type = $entry.Type; Existed = $false; Value = $null; KeyExisted = $false; OriginalType = $null }
        if (Test-Path -Path $entry.Path) {
            $rec.KeyExisted = $true
            $props = Get-ItemProperty -Path $entry.Path -ErrorAction SilentlyContinue
            if ($null -ne $props -and ($props.PSObject.Properties.Name -contains $entry.Name)) {
                $rec.Existed = $true
                # Luu ca KIEM tra goc (String/DWord/QWord/Binary/...) de Restore khong doi kieu du lieu.
                $keyItem = Get-Item -Path $entry.Path -ErrorAction SilentlyContinue
                $kindName = if ($entry.Name -ieq '(Default)') { '' } else { $entry.Name }
                try { $rec.OriginalType = [string]$keyItem.GetValueKind($kindName) } catch { $rec.OriginalType = $null }
                $rawOrig = $keyItem.GetValue($kindName)
                if ($rec.OriginalType -eq 'Binary') {
                    $rec.Value = [Convert]::ToBase64String([byte[]]$rawOrig)
                }
                elseif ($rec.OriginalType -eq 'MultiString') {
                    $rec.Value = @($rawOrig | ForEach-Object { [string]$_ })
                }
                else {
                    $rec.Value = [string]$rawOrig
                }
            }
        }
        $regOriginal += $rec
    }
    $regOriginal | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $dir 'registry-original-values.json') -Encoding UTF8

    # --- Luu trang thai goc cua service ---
    $svcBackup = @()
    foreach ($svc in $Selection.Services) {
        $cim = Get-CimInstance -ClassName Win32_Service -Filter "Name='$($svc.Name)'" -ErrorAction SilentlyContinue
        if ($cim) {
            $svcBackup += @{ Name = $svc.Name; Existed = $true; StartMode = [string]$cim.StartMode; State = [string]$cim.State }
        }
        else {
            $svcBackup += @{ Name = $svc.Name; Existed = $false; StartMode = $null; State = $null }
        }
    }
    $svcBackup | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $dir 'services-backup.json') -Encoding UTF8

    # --- Luu trang thai goc cua scheduled tasks (de Restore bat lai duoc) ---
    $taskBackup = @()
    $seenTask = @{}
    foreach ($task in $Selection.ScheduledTasks) {
        $tkey = "$($task.TaskPath)|$($task.TaskName)"
        if ($seenTask.ContainsKey($tkey)) { continue }
        $seenTask[$tkey] = $true
        $taskBackup += Get-ScheduledTaskStateRecord -TaskPath $task.TaskPath -TaskName $task.TaskName
    }
    $taskBackup | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $dir 'scheduledtasks-backup.json') -Encoding UTF8

    # --- Luu trang thai goc cua power plan / fsutil / bcdedit (chi khi cac lenh do se chay) ---
    $cmdIds = @($Selection.Commands | ForEach-Object { $_.Id })
    if ($cmdIds -contains 'UltimatePerformance') {
        @{ OriginalSchemeGuid = (Get-ActivePowerSchemeGuid) } | ConvertTo-Json -Depth 3 |
            Set-Content -Path (Join-Path $dir 'power-scheme-backup.json') -Encoding UTF8
    }
    if ($cmdIds -contains 'DisableLastAccess') {
        @{ DisableLastAccess = (Get-DisableLastAccessValue) } | ConvertTo-Json -Depth 3 |
            Set-Content -Path (Join-Path $dir 'fsutil-backup.json') -Encoding UTF8
    }
    if ($cmdIds -contains 'DisableDynamicTick') {
        $dtState = Get-DynamicTickState
        @{ Present = $dtState.Present; Value = $dtState.Value; Queried = $dtState.Queried } | ConvertTo-Json -Depth 3 |
            Set-Content -Path (Join-Path $dir 'bcdedit-backup.json') -Encoding UTF8
    }

    # --- Luu DNS goc (chi khi se doi DNS) ---
    if ($Script:DnsFlag) {
        try {
            $dnsBackup = @(Get-DnsTargetAdapters | ForEach-Object {
                $cfg = Get-DnsClientServerAddress -InterfaceIndex $_.InterfaceIndex -ErrorAction SilentlyContinue
                @{ InterfaceAlias = $_.Name; InterfaceIndex = $_.InterfaceIndex; ServerAddresses = @($cfg.ServerAddresses) }
            })
            $dnsBackup | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $dir 'dns-backup.json') -Encoding UTF8
        }
        catch { Write-Log ("Khong luu duoc DNS goc: {0}" -f $_.Exception.Message) 'Warn' }
    }

    # --- Luu danh sach Appx truoc khi go (de doi chieu) ---
    try {
        $all = Get-AppxPackage -AllUsers -ErrorAction Stop
    }
    catch {
        $all = Get-AppxPackage -ErrorAction SilentlyContinue
    }
    @($all | Select-Object Name, PackageFamilyName, PackageFullName, NonRemovable, Version) |
        ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $dir 'appx-before.json') -Encoding UTF8

    '[]' | Set-Content -Path (Join-Path $dir 'removed-appx.json') -Encoding UTF8
    Write-Log 'Da luu backup registry + service + Appx.' 'Success'
    return $dir
}

function Save-RemovedAppx {
    param([string]$BackupDir, [array]$Removed)
    if (-not $BackupDir -or $Removed.Count -eq 0) { return }
    $path = Join-Path $BackupDir 'removed-appx.json'
    $existing = @()
    if (Test-Path $path) {
        try { $existing = @(Read-JsonArrayFile -Path $path) } catch { $existing = @() }
    }
    $merged = @($existing) + @($Removed)
    $merged | ConvertTo-Json -Depth 5 | Set-Content -Path $path -Encoding UTF8
}

function Invoke-AppxRemoval {
    param(
        [hashtable]$Selection,
        [string]$BackupDir
    )
    Write-Log '--- Debloat Appx ---'
    if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) {
        Write-Log 'Host hien tai KHONG co Get-AppxPackage (thuong la PowerShell 7): khong go duoc Appx o host nay. Hay chay bang Windows PowerShell 5.1 - file .bat hoac lenh irm se tu mo lai bang powershell.exe.' 'Warn'
        return @()
    }
    $removed = @()

    $installed = @()
    try { $installed = @(Get-AppxPackage -AllUsers -ErrorAction Stop) }
    catch {
        Write-Log 'Khong lay duoc Appx -AllUsers (can Admin) - thu danh sach user hien tai.' 'Warn'
        $installed = @(Get-AppxPackage -ErrorAction SilentlyContinue)
    }
    $provisioned = @()
    try { $provisioned = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop) }
    catch { Write-Log 'Khong lay duoc danh sach Appx provisioned (can Admin + Intune khong khoa). Bo qua phan provisioned, chi go ban da cai.' 'Debug' }

    foreach ($item in $Selection.Appx) {
        $pattern = $item.Pattern
        $matchedInstalled = @($installed | Where-Object {
            ($_.PackageFamilyName -like $pattern) -or ($_.Name -like $pattern)
        })
        $matchedProv = @($provisioned | Where-Object {
            ($_.DisplayName -like $pattern) -or ($_.PackageName -like $pattern)
        })

        if ($matchedInstalled.Count -eq 0 -and $matchedProv.Count -eq 0) {
            Write-Log "Appx khong co tren may (bo qua): $pattern - $($item.Description)" 'Debug'
            continue
        }

        foreach ($pkg in $matchedInstalled) {
            if (Test-IsProtectedAppx -FamilyName $pkg.PackageFamilyName -DisplayName $pkg.Name) {
                Write-Log "BO QUA Appx duoc bao ve: $($pkg.PackageFamilyName)" 'Warn'
                continue
            }
            if ($pkg.NonRemovable) {
                Write-Log "BO QUA Appx khong go duoc (NonRemovable): $($pkg.PackageFamilyName)" 'Warn'
                continue
            }
            if ($Script:IsDryRun) {
                Write-Log "WOULD REMOVE Appx: $($pkg.PackageFullName) | $($item.Description)"
            }
            else {
                try {
                    # Lay ten hien thi than thien tu manifest truoc khi go ( de Restore-Appx tim tren Store cho dung,
                    # vi ten noi bo nhu MicrosoftWindows.Client.WebExperience tim bang winget --name se khong ra).
                    $displayName = [string]$pkg.Name
                    try {
                        $manifest = Get-AppxPackageManifest -Package $pkg.PackageFullName -ErrorAction Stop
                        $firstApp = @($manifest.Package.Applications.Application) | Select-Object -First 1
                        if ($firstApp -and $firstApp.DisplayName -and ([string]$firstApp.DisplayName) -notlike 'ms-resource:*') {
                            $displayName = [string]$firstApp.DisplayName
                        }
                    }
                    catch { }
                    Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers -ErrorAction Stop
                    Write-Log "Da go Appx: $($pkg.Name)" 'Success'
                    $removed += @{ Name = [string]$pkg.Name; DisplayName = $displayName; PackageFamilyName = [string]$pkg.PackageFamilyName; PackageFullName = [string]$pkg.PackageFullName; Pattern = $pattern }
                }
                catch { Write-Log ("Go Appx that bai {0}: {1}" -f $pkg.PackageFamilyName, $_.Exception.Message) 'Warn' }
            }
        }

        foreach ($prov in $matchedProv) {
            if (Test-IsProtectedAppx -DisplayName $prov.DisplayName -PackageName $prov.PackageName) {
                Write-Log "BO QUA provisioned duoc bao ve: $($prov.PackageName)" 'Warn'
                continue
            }
            if ($Script:IsDryRun) {
                Write-Log "WOULD REMOVE provisioned Appx: $($prov.PackageName)"
            }
            else {
                try {
                    Remove-ProvisionedAppxPackage -Online -PackageName $prov.PackageName -ErrorAction Stop | Out-Null
                    Write-Log "Da go provisioned Appx: $($prov.DisplayName)" 'Success'
                    $removed += @{ Name = [string]$prov.DisplayName; DisplayName = [string]$prov.DisplayName; PackageFamilyName = [string]$prov.PackageName; PackageFullName = [string]$prov.PackageName; Pattern = $pattern }
                }
                catch { Write-Log ("Go provisioned that bai {0}: {1}" -f $prov.PackageName, $_.Exception.Message) 'Warn' }
            }
        }
    }

    if (-not $Script:IsDryRun) { Save-RemovedAppx -BackupDir $BackupDir -Removed $removed }
    return $removed
}

function Invoke-RegistryTweaksApply {
    param([hashtable]$Selection)
    Write-Log '--- Registry tweaks ---'
    foreach ($entry in $Selection.Registry) {
        $target = "$($entry.Path)\$($entry.Name)"
        if ($Script:IsDryRun) {
            Write-Log "WOULD SET $target = $($entry.Value) [$($entry.Type)] | $($entry.Description)"
        }
        else {
            try {
                Set-RegistryValueSafe -Path $entry.Path -Name $entry.Name -Value $entry.Value -Type $entry.Type
                Write-Log "Da set: $target = $($entry.Value) | $($entry.Description)" 'Success'
            }
            catch { Write-Log ("Set registry that bai {0}: {1}" -f $target, $_.Exception.Message) 'Warn' }
        }
    }
}

function Invoke-ServiceTweaksApply {
    param([hashtable]$Selection)
    Write-Log '--- Services ---'
    foreach ($svc in $Selection.Services) {
        if ($Script:NeverDisableServices -contains $svc.Name) {
            Write-Log "AN TOAN CHAN: khong bao gio dung toi service cot loi: $($svc.Name)" 'Error'
            continue
        }
        if ($Script:IsDryRun) {
            Write-Log "WOULD SET SERVICE $($svc.Name) StartupType=$($svc.StartupType) | $($svc.Description)"
            continue
        }
        $existing = Get-Service -Name $svc.Name -ErrorAction SilentlyContinue
        if (-not $existing) {
            Write-Log "Service khong ton tai tren may nay (bo qua): $($svc.Name)" 'Debug'
            continue
        }
        try {
            Set-Service -Name $svc.Name -StartupType $svc.StartupType -ErrorAction Stop
            $stopWarning = $null
            if ($svc.StartupType -eq 'Disabled' -and $existing.Status -eq 'Running') {
                try { Stop-Service -Name $svc.Name -Force -ErrorAction Stop }
                catch { $stopWarning = $_.Exception.Message }
            }
            if ($stopWarning) {
                # Khong bao thanh cong tron: StartupType da Disabled nhung service van dang chay (se tu dung sau reboot)
                Write-Log "Da set service $($svc.Name) = $($svc.StartupType) nhung CHUA dung duoc (se dung sau reboot): $stopWarning | $($svc.Description)" 'Warn'
            }
            else {
                Write-Log "Da set service $($svc.Name) = $($svc.StartupType) | $($svc.Description)" 'Success'
            }
        }
        catch {
            # Du phong bang sc.exe khi Set-Service bi chan
            $scMap = @{ Disabled = 'disabled'; Manual = 'demand'; Automatic = 'auto' }
            try {
                & sc.exe config $svc.Name start= $scMap[$svc.StartupType] | Out-Null
                # sc.exe khong nem exception khi loi - bat buoc kiem tra exit code, neu khong se bao thanh cong gia
                if ($LASTEXITCODE -ne 0) { throw "sc.exe config tra exit code $LASTEXITCODE" }
                Write-Log "Da set service (sc.exe) $($svc.Name) = $($svc.StartupType)" 'Success'
            }
            catch { Write-Log ("Set service that bai {0}: {1}" -f $svc.Name, $_.Exception.Message) 'Warn' }
        }
    }
}

function Invoke-ScheduledTaskTweaksApply {
    param([hashtable]$Selection)
    Write-Log '--- Scheduled tasks (telemetry) ---'
    foreach ($task in $Selection.ScheduledTasks) {
        $full = "$($task.TaskPath)$($task.TaskName)"
        if ($Script:IsDryRun) {
            Write-Log "WOULD DISABLE TASK: $full | $($task.Description)"
            continue
        }
        try {
            $found = Get-ScheduledTask -TaskPath $task.TaskPath -TaskName $task.TaskName -ErrorAction Stop
            Disable-ScheduledTask -InputObject $found -Confirm:$false -ErrorAction Stop | Out-Null
            Write-Log "Da tat task: $full" 'Success'
        }
        catch { Write-Log "Task khong ton tai hoac khong tat duoc (bo qua): $full" 'Debug' }
    }
}

function Invoke-CommandTweaksApply {
    param([hashtable]$Selection)
    Write-Log '--- Lenh he thong dac biet ---'
    foreach ($cmd in $Selection.Commands) {
        switch ($cmd.Id) {
            'UltimatePerformance' {
                if ($Script:IsDryRun) {
                    Write-Log 'WOULD RUN: powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 (Ultimate Performance) roi setactive'
                }
                else {
                    try {
                        $out = & powercfg.exe -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 2>&1
                        if ($LASTEXITCODE -ne 0) { throw "powercfg -duplicatescheme tra exit code $LASTEXITCODE : $($out | Out-String)" }
                        $text = ($out | Out-String)
                        $m = [regex]::Match($text, '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')
                        if (-not $m.Success) { throw "Khong parse duoc GUID tu output powercfg duplicatescheme" }
                        $guid = $m.Value
                        & powercfg.exe /setactive $guid | Out-Null
                        if ($LASTEXITCODE -ne 0) { throw "powercfg /setactive tra exit code $LASTEXITCODE" }
                        Write-Log "Da kich hoat Ultimate Performance ($guid)" 'Success'
                    }
                    catch { Write-Log ("Kich hoat Ultimate Performance that bai: {0}" -f $_.Exception.Message) 'Warn' }
                }
            }
            'DisableLastAccess' {
                if ($Script:IsDryRun) {
                    Write-Log 'WOULD RUN: fsutil behavior set disablelastaccess 1'
                }
                else {
                    try {
                        $o = & fsutil.exe behavior set disablelastaccess 1 2>&1
                        if ($LASTEXITCODE -ne 0) { throw "fsutil tra exit code $LASTEXITCODE : $($o | Out-String)" }
                        Write-Log "fsutil disablelastaccess: $o" 'Success'
                    }
                    catch { Write-Log ("fsutil that bai: {0}" -f $_.Exception.Message) 'Warn' }
                }
            }
            'DisableDynamicTick' {
                if ($Script:IsDryRun) {
                    Write-Log 'WOULD RUN: bcdedit /set disabledynamictick yes'
                }
                else {
                    try {
                        & bcdedit.exe /set disabledynamictick yes | Out-Null
                        if ($LASTEXITCODE -ne 0) { throw "bcdedit tra exit code $LASTEXITCODE" }
                        Write-Log 'Da tat dynamic tick (can reboot). Hoan tac: bcdedit /deletevalue disabledynamictick' 'Success'
                    }
                    catch { Write-Log ("bcdedit that bai: {0}" -f $_.Exception.Message) 'Warn' }
                }
            }
            'OneDriveUninstall' {
                if ($Script:IsDryRun) {
                    Write-Log 'WOULD RUN: OneDriveSetup.exe /uninstall (neu co)'
                }
                else {
                    $setup = $null
                    foreach ($cand in @("$env:SystemRoot\SysWOW64\OneDriveSetup.exe", "$env:SystemRoot\System32\OneDriveSetup.exe")) {
                        if (Test-Path $cand) { $setup = $cand; break }
                    }
                    if ($setup) {
                        try {
                            $odProc = Start-Process -FilePath $setup -ArgumentList '/uninstall' -PassThru -NoNewWindow -ErrorAction Stop
                            $odProc.WaitForExit()
                            if ($odProc.ExitCode -ne 0) { throw "OneDriveSetup /uninstall tra exit code $($odProc.ExitCode)" }
                            Write-Log 'Da go OneDrive. Thu muc con sot lai co the xoa thu cong trong %USERPROFILE%\OneDrive.' 'Success'
                        }
                        catch { Write-Log ("Go OneDrive that bai: {0}" -f $_.Exception.Message) 'Warn' }
                    }
                    else { Write-Log 'Khong tim thay OneDriveSetup.exe - OneDrive co the da duoc go.' 'Warn' }
                }
            }
            'DefenderOff' {
                if ($Script:IsDryRun) {
                    Write-Log 'WOULD RUN (INSANE): Set-MpPreference -DisableRealtimeMonitoring $true - LUU Y can tat Tamper Protection truoc trong Windows Security.'
                }
                else {
                    Write-Log 'INSANE: dang thu tat Defender realtime. Neu that bai, hay vao Windows Security > Virus & threat protection > Manage settings > tat Tamper Protection roi chay lai.' 'Warn'
                    try {
                        Set-MpPreference -DisableRealtimeMonitoring $true -ErrorAction Stop
                        Write-Log 'Da tat Defender realtime monitoring.' 'Success'
                    }
                    catch { Write-Log ("Khong tat duoc Defender (Tamper Protection dang bat la nguyen nhan thuong gap): {0}" -f $_.Exception.Message) 'Error' }
                }
            }
            default {
                if ($Script:IsDryRun) { Write-Log "WOULD RUN command: $($cmd.Id) | $($cmd.Description)" }
            }
        }
    }
}

function Get-DnsTargetAdapters {
    # Chi card vat ly co default route (IPv4 0.0.0.0/0 hoac IPv6 ::/0) - tranh dung VPN/adapter phu khong lien quan.
    # Khong tim duoc default route nao thi fallback moi card vat ly dang Up nhu truoc.
    $physicalUp = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
    $routeIndexes = @()
    try {
        $routeIndexes = @(Get-NetRoute -ErrorAction Stop |
            Where-Object { $_.DestinationPrefix -in @('0.0.0.0/0', '::/0') } |
            Select-Object -ExpandProperty InterfaceIndex -Unique)
    }
    catch { }
    if ($routeIndexes.Count -gt 0) {
        $targeted = @($physicalUp | Where-Object { $routeIndexes -contains $_.InterfaceIndex })
        if ($targeted.Count -gt 0) { return $targeted }
    }
    return $physicalUp
}

function Invoke-OptionalDnsApply {
    if (-not $Script:DnsFlag) { return }
    Write-Log '--- DNS Cloudflare (tuy chon duoc tick) ---'
    if ($Script:IsDryRun) {
        Write-Log 'WOULD SET DNS 1.1.1.1 / 1.0.0.1 cho cac card mang vat ly dang dung.'
        return
    }
    try {
        $adapters = @(Get-DnsTargetAdapters)
        foreach ($ad in $adapters) {
            try {
                Set-DnsClientServerAddress -InterfaceIndex $ad.InterfaceIndex -ServerAddresses @('1.1.1.1', '1.0.0.1') -ErrorAction Stop
                Write-Log "Da doi DNS Cloudflare cho: $($ad.Name)" 'Success'
            }
            catch { Write-Log ("Doi DNS that bai {0}: {1}" -f $ad.Name, $_.Exception.Message) 'Warn' }
        }
    }
    catch { Write-Log ("Khong doi duoc DNS: {0}" -f $_.Exception.Message) 'Warn' }
}

function Invoke-DebloatRun {
    param(
        [hashtable]$Selection,
        [string]$PresetName
    )
    Write-Log ("===== BAT DAU Debloat preset {0} (Appx={1}, Registry={2}, Services={3}, Tasks={4}, Commands={5}) =====" -f
        $PresetName, $Selection.Appx.Count, $Selection.Registry.Count, $Selection.Services.Count, $Selection.ScheduledTasks.Count, $Selection.Commands.Count)

    $backupDir = $null
    if (-not $Script:IsDryRun) {
        $backupDir = New-BackupSet -Selection $Selection -PresetName $PresetName
        if (-not $Script:SkipRestorePointFlag) { New-RestorePoint -PresetName $PresetName }
    }
    else {
        Write-Log 'CHE DO DRY-RUN: chi xem truoc, khong thay doi gi ca.' 'Warn'
    }

    Invoke-AppxRemoval -Selection $Selection -BackupDir $backupDir | Out-Null
    Invoke-RegistryTweaksApply -Selection $Selection
    Invoke-ServiceTweaksApply -Selection $Selection
    Invoke-ScheduledTaskTweaksApply -Selection $Selection
    Invoke-CommandTweaksApply -Selection $Selection
    Invoke-OptionalDnsApply

    Write-Log '===== HOAN TAT =====' 'Success'
    if ($Script:IsDryRun) {
        Write-Log 'Day la Dry-Run. Chay lai khong co -DryRun de ap dung that.'
    }
    else {
        Write-Log "Backup nam o: $backupDir"
        Write-Log 'HOI PHUC: mo lai GUI va nhan nut Restore, hoac chay: .\Win11Debloat.ps1 -Restore' 'Success'
        Write-Log 'Can khoi dong lai may de nhieu thay doi co hieu luc (HAGS, power plan, registry).' 'Warn'
    }
    return $backupDir
}

function New-AppxRestoreScript {
    param(
        [string]$BackupDir,
        [array]$Removed
    )
    # Ban patched: thu tu khoi phuc la (1) dang ky lai tu AppXManifest.xml con sot tren dia,
    # (2) goi staged con sot, (3) winget theo TEN HIEN THI (khong dung ten noi bo nhu
    # MicrosoftWindows.Client.WebExperience vi winget --name se khong tim thay).
    # Luu y trung thuc: app da go ca ban provisioned thi thu muc WindowsApps thuong da bi xoa,
    # nen buoc 1-2 la best-effort; buoc 3 / cai thu cong tu Store la duong chinh.
    $header = @'
# Win11ExtremeDebloat - Restore Appx (file tu dong sinh khi Restore)
# Chay bang PowerShell quyen Admin: .\Restore-Appx.ps1
$apps = @(
'@
    $appLines = @()
    foreach ($r in $Removed) {
        $safeName = ([string]$r.Name) -replace "'", "''"
        $safeDisplay = ([string]$r.DisplayName) -replace "'", "''"
        $safeFullName = ([string]$r.PackageFullName) -replace "'", "''"
        $appLines += "    @{ Name = '$safeName'; DisplayName = '$safeDisplay'; PackageFullName = '$safeFullName' }"
    }
    $body = @'
)
$displayNames = @{
    'Microsoft.BingNews' = 'Microsoft News'
    'Microsoft.BingWeather' = 'MSN Weather'
    'Microsoft.MicrosoftSolitaireCollection' = 'Microsoft Solitaire Collection'
    'Clipchamp.Clipchamp' = 'Clipchamp'
    'SpotifyAB.SpotifyMusic' = 'Spotify'
    'Microsoft.SkypeApp' = 'Skype'
    'Microsoft.People' = 'People'
    'Microsoft.GetHelp' = 'Get Help'
    'Microsoft.GamingApp' = 'Xbox'
    'Microsoft.XboxApp' = 'Xbox'
    'Microsoft.WindowsStore' = 'Microsoft Store'
    'Microsoft.OutlookForWindows' = 'Outlook'
    'Microsoft.Copilot' = 'Microsoft Copilot'
    'Microsoft.Todos' = 'Microsoft To Do'
    'Microsoft.PowerAutomateDesktop' = 'Power Automate'
    'Microsoft.DevHome' = 'Dev Home'
    'MicrosoftWindows.Client.WebExperience' = 'Windows Widgets'
    'Microsoft.MixedReality.Portal' = 'Mixed Reality Portal'
}
$failedRestore = 0
foreach ($app in $apps) {
    Write-Host "Dang khoi phuc: $($app.Name)"
    $registered = $false
    $candidates = @()
    if ($app.PackageFullName) {
        $candidates += (Join-Path (Join-Path $env:ProgramFiles 'WindowsApps') ($app.PackageFullName + '\AppXManifest.xml'))
    }
    $staged = Get-AppxPackage -AllUsers -Name $app.Name -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($staged) { $candidates += (Join-Path $staged.InstallLocation 'AppXManifest.xml') }
    foreach ($manifestPath in $candidates) {
        if (-not $manifestPath -or -not (Test-Path $manifestPath)) { continue }
        try {
            Add-AppxPackage -DisableDevelopmentMode -Register $manifestPath -ErrorAction Stop
            Write-Host "  Da dang ky lai tu dia: $manifestPath"
            $registered = $true
            break
        }
        catch { Write-Warning "  Dang ky lai that bai ($manifestPath): $($_.Exception.Message)" }
    }
    if ($registered) { continue }
    $display = $app.DisplayName
    if (-not $display -or $display -like 'ms-resource:*') { $display = $displayNames[$app.Name] }
    if (-not $display) { $display = $app.Name }
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Warning "  Khong co winget tren may nay - hay cai thu cong tu Microsoft Store: $display"
        $failedRestore++
        continue
    }
    Write-Host "  Cai lai tu Microsoft Store (winget, ten hien thi: $display)"
    winget install --name $display --source msstore --accept-package-agreements --accept-source-agreements
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "  winget cai that bai (exit $LASTEXITCODE): $display"
        $failedRestore++
    }
}
Write-Host "Xong. $failedRestore app khong khoi phuc duoc bang script nay - hay cai thu cong tu Microsoft Store theo ten hien thi o tren."
'@
    $text = $header + "`n" + ($appLines -join "`n") + "`n" + $body
    Set-Content -Path (Join-Path $BackupDir 'Restore-Appx.ps1') -Value $text -Encoding UTF8
}

function Get-BackupFolders {
    param([string]$Root = '')
    if (-not $Root) {
        try { $Root = Get-BackupRoot } catch { return @() }
    }
    return @(Get-ChildItem -Path $Root -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName 'manifest.json') } |
        Sort-Object -Property LastWriteTime)
}

function Restore-Backup {
    param(
        [string]$BackupPath = '',
        [switch]$Aggregate,
        [string]$BackupRoot = ''
    )
    Write-Log "===== RESTORE tu backup: $(if ($Aggregate) { 'hop nhat (aggregate)' } else { $BackupPath }) ====="
    if ($Script:IsDryRun) { Write-Log 'CHE DO DRY-RUN: chi xem truoc qua trinh restore.' 'Warn' }

    # Xac dinh thu muc backup. Che do Aggregate hop nhat MOI backup theo thu tu cu -> moi:
    # moi muc (registry/service/task/...) lay trang thai goc SOM NHAT tung duoc ghi nhan.
    # Nho vay Restore mac dinh luon ve dung trang thai truoc lan chay dau tien, ke ca khi da Apply
    # nhieu preset khac nhau theo thoi gian (baseline don le chi chua selection cua lan chay dau).
    $folders = @()
    if ($Aggregate) {
        $folders = @(Get-BackupFolders -Root $BackupRoot | ForEach-Object { $_.FullName })
        if ($folders.Count -eq 0) { throw 'Khong co backup nao de hop nhat.' }
        Write-Log "Hop nhat $($folders.Count) thu muc backup (cu nhat -> moi nhat)."
    }
    else {
        if (-not $BackupPath -or -not (Test-Path -Path $BackupPath) -or -not (Test-Path (Join-Path $BackupPath 'manifest.json'))) {
            throw "Khong phai thu muc backup hop le (thieu manifest.json): $BackupPath"
        }
        $folders = @($BackupPath)
    }
    $appxOutDir = $folders[0]

    # .reg import: moi ten file chi import tu thu muc cu nhat chua no
    $regImportPaths = @()
    $seenRegFile = @{}
    foreach ($folder in $folders) {
        foreach ($f in @(Get-ChildItem -Path $folder -Filter '*.reg' -File -ErrorAction SilentlyContinue)) {
            if (-not $seenRegFile.ContainsKey($f.Name)) {
                $seenRegFile[$f.Name] = $true
                $regImportPaths += $f.FullName
            }
        }
    }

    # Hop nhat records: ban ghi som nhat cua tung muc thang
    $mergedRegRecords = @(); $seenReg = @{}
    $mergedSvcRecords = @(); $seenSvc = @{}
    $mergedTaskRecords = @(); $seenTaskRec = @{}
    $mergedDnsRecords = @(); $seenDns = @{}
    $mergedRemoved = @(); $seenRemoved = @{}
    $manifestPresets = @()
    $hasPowerRec = $false; $powerGuid = $null
    $hasFsRec = $false; $fsLastAccess = $null
    $hasBcdRec = $false; $bcdState = $null
    foreach ($folder in $folders) {
        try {
            $man = Get-Content -Path (Join-Path $folder 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($man.Preset) { $manifestPresets += [string]$man.Preset }
        }
        catch { }
        $rp = Join-Path $folder 'registry-original-values.json'
        if (Test-Path $rp) {
            foreach ($rec in @(Read-JsonArrayFile -Path $rp)) {
                $k = "$($rec.Path)|$($rec.Name)"
                if (-not $seenReg.ContainsKey($k)) { $seenReg[$k] = $true; $mergedRegRecords += $rec }
            }
        }
        $sp = Join-Path $folder 'services-backup.json'
        if (Test-Path $sp) {
            foreach ($rec in @(Read-JsonArrayFile -Path $sp)) {
                if (-not $seenSvc.ContainsKey([string]$rec.Name)) { $seenSvc[[string]$rec.Name] = $true; $mergedSvcRecords += $rec }
            }
        }
        $tp = Join-Path $folder 'scheduledtasks-backup.json'
        if (Test-Path $tp) {
            foreach ($rec in @(Read-JsonArrayFile -Path $tp)) {
                $k = "$($rec.TaskPath)|$($rec.TaskName)"
                if (-not $seenTaskRec.ContainsKey($k)) { $seenTaskRec[$k] = $true; $mergedTaskRecords += $rec }
            }
        }
        $dp = Join-Path $folder 'dns-backup.json'
        if (Test-Path $dp) {
            foreach ($rec in @(Read-JsonArrayFile -Path $dp)) {
                $k = if ($rec.InterfaceAlias) { [string]$rec.InterfaceAlias } else { 'IDX' + $rec.InterfaceIndex }
                if (-not $seenDns.ContainsKey($k)) { $seenDns[$k] = $true; $mergedDnsRecords += $rec }
            }
        }
        $appxP = Join-Path $folder 'removed-appx.json'
        if (Test-Path $appxP) {
            try {
                foreach ($r in @(Read-JsonArrayFile -Path $appxP)) {
                    $k = if ($r.PackageFullName) { [string]$r.PackageFullName } else { [string]$r.Name }
                    if ($k -and -not $seenRemoved.ContainsKey($k)) { $seenRemoved[$k] = $true; $mergedRemoved += $r }
                }
            }
            catch { }
        }
        if (-not $hasPowerRec) {
            $pp = Join-Path $folder 'power-scheme-backup.json'
            if (Test-Path $pp) {
                try {
                    $prec = Get-Content -Path $pp -Raw -Encoding UTF8 | ConvertFrom-Json
                    $powerGuid = [string]$prec.OriginalSchemeGuid
                    $hasPowerRec = $true
                }
                catch { Write-Log ("Doc power-scheme-backup.json loi: {0}" -f $_.Exception.Message) 'Warn' }
            }
        }
        if (-not $hasFsRec) {
            $fp = Join-Path $folder 'fsutil-backup.json'
            if (Test-Path $fp) {
                try {
                    $frec = Get-Content -Path $fp -Raw -Encoding UTF8 | ConvertFrom-Json
                    $fsLastAccess = $frec.DisableLastAccess
                    $hasFsRec = $true
                }
                catch { Write-Log ("Doc fsutil-backup.json loi: {0}" -f $_.Exception.Message) 'Warn' }
            }
        }
        if (-not $hasBcdRec) {
            $bp = Join-Path $folder 'bcdedit-backup.json'
            if (Test-Path $bp) {
                try {
                    $brec = Get-Content -Path $bp -Raw -Encoding UTF8 | ConvertFrom-Json
                    $bcdState = @{ Present = [bool]$brec.Present; Value = $brec.Value; Queried = [bool]$brec.Queried }
                    $hasBcdRec = $true
                }
                catch { Write-Log ("Doc bcdedit-backup.json loi: {0}" -f $_.Exception.Message) 'Warn' }
            }
        }
    }

    # 1) Registry .reg imports
    $regFiles = @($regImportPaths | ForEach-Object { Get-Item -Path $_ })
    foreach ($f in $regFiles) {
        if ($Script:IsDryRun) {
            Write-Log "WOULD IMPORT registry backup: $($f.Name)"
        }
        else {
            try {
                & reg.exe import $f.FullName | Out-Null
                if ($LASTEXITCODE -eq 0) { Write-Log "Da import: $($f.Name)" 'Success' }
                else { Write-Log "Import registry that bai (exit $LASTEXITCODE): $($f.Name)" 'Warn' }
            }
            catch { Write-Log ("Import registry loi {0}: {1}" -f $f.Name, $_.Exception.Message) 'Warn' }
        }
    }

    # 2) Xoa registry value khong ton tai truoc do / dat lai gia tri goc (ke ca KIEM tra goc neu backup co luu)
    foreach ($rec in $mergedRegRecords) {
        if ($Script:IsDryRun) {
            if ($rec.Existed) { Write-Log "WOULD RESTORE registry $($rec.Path)\$($rec.Name) = $($rec.Value)" }
            else { Write-Log "WOULD REMOVE registry value $($rec.Path)\$($rec.Name) (truoc do khong ton tai)" }
        }
        else {
            try {
                if ($rec.Existed) {
                    $restoreType = [string]$rec.Type
                    if (($rec.PSObject.Properties.Name -contains 'OriginalType') -and ($rec.OriginalType -in @('String', 'ExpandString', 'Binary', 'DWord', 'MultiString', 'QWord'))) {
                        $restoreType = [string]$rec.OriginalType
                    }
                    $restoreValue = $rec.Value
                    if ($restoreType -eq 'Binary' -and $restoreValue -is [string]) {
                        $restoreValue = [Convert]::FromBase64String($restoreValue)
                    }
                    elseif ($restoreType -eq 'MultiString') {
                        $restoreValue = @($restoreValue)
                    }
                    Set-RegistryValueSafe -Path $rec.Path -Name $rec.Name -Value $restoreValue -Type $restoreType
                }
                else {
                    # Backup cu khong co KeyExisted -> mac dinh $false; ham xu ly (Default) se chi xoa key neu key da rong sau khi xoa default
                    $keyExisted = $false
                    if ($rec.PSObject.Properties.Name -contains 'KeyExisted') { $keyExisted = [bool]$rec.KeyExisted }
                    Remove-RegistryValueSafe -Path $rec.Path -Name $rec.Name -KeyExisted $keyExisted
                }
            }
            catch { Write-Log ("Restore registry that bai {0}\{1}: {2}" -f $rec.Path, $rec.Name, $_.Exception.Message) 'Warn' }
        }
    }

    # 3) Services ve StartMode goc (ke ca Boot/System qua sc.exe, khong bo qua im lang)
    $svcMap = @{ Auto = 'Automatic'; Automatic = 'Automatic'; Manual = 'Manual'; Disabled = 'Disabled'; Demand = 'Manual' }
    foreach ($rec in $mergedSvcRecords) {
        if (-not $rec.Existed) { continue }
        $isBootSystem = ([string]$rec.StartMode -in @('Boot', 'System'))
        $target = $svcMap[[string]$rec.StartMode]
        if (-not $isBootSystem -and -not $target) {
            Write-Log "StartMode goc khong xu ly duoc: $($rec.Name) = $($rec.StartMode) (bo qua)" 'Warn'
            continue
        }
        if ($Script:NeverDisableServices -contains $rec.Name -and $target -eq 'Disabled') { continue }
        if ($Script:IsDryRun) {
            Write-Log "WOULD RESTORE SERVICE $($rec.Name) StartupType=$(if ($isBootSystem) { $rec.StartMode } else { $target })"
        }
        else {
            try {
                if ($isBootSystem) {
                    & sc.exe config $rec.Name start= ([string]$rec.StartMode).ToLower() | Out-Null
                    if ($LASTEXITCODE -ne 0) { throw "sc.exe config tra exit code $LASTEXITCODE" }
                }
                else {
                    Set-Service -Name $rec.Name -StartupType $target -ErrorAction Stop
                }
                if ($target -ne 'Disabled' -and $rec.State -eq 'Running') {
                    try { Start-Service -Name $rec.Name -ErrorAction Stop }
                    catch { Write-Log ("Khong start lai duoc service {0}: {1}" -f $rec.Name, $_.Exception.Message) 'Warn' }
                }
                Write-Log "Da khoi phuc service $($rec.Name) = $(if ($isBootSystem) { $rec.StartMode } else { $target })" 'Success'
            }
            catch { Write-Log ("Khoi phuc service that bai {0}: {1}" -f $rec.Name, $_.Exception.Message) 'Warn' }
        }
    }

    # 4) DNS goc (khop theo TEN card mang truoc - InterfaceIndex co the da thay doi sau reboot)
    foreach ($rec in $mergedDnsRecords) {
        $targetIdx = [int]$rec.InterfaceIndex
        try {
            $adNow = Get-NetAdapter -Name ([string]$rec.InterfaceAlias) -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($adNow) { $targetIdx = [int]$adNow.InterfaceIndex }
        }
        catch { }
        $addrs = @($rec.ServerAddresses | Where-Object { $_ })
        if ($addrs.Count -eq 0) { continue }
        if ($Script:IsDryRun) {
            Write-Log "WOULD RESTORE DNS cho $($rec.InterfaceAlias) (index $targetIdx): $($addrs -join ', ')"
            continue
        }
        try {
            Set-DnsClientServerAddress -InterfaceIndex $targetIdx -ServerAddresses $addrs -ErrorAction Stop
            Write-Log "Da khoi phuc DNS cho $($rec.InterfaceAlias) (index $targetIdx)" 'Success'
        }
        catch { Write-Log ("Khoi phuc DNS that bai {0}: {1}" -f $rec.InterfaceAlias, $_.Exception.Message) 'Warn' }
    }

    # 4b) Scheduled tasks ve trang thai goc (bat lai task da tat o buoc Apply)
    if ($mergedTaskRecords.Count -gt 0) {
        Restore-ScheduledTaskStates -Records $mergedTaskRecords
    }

    # 4c) Power plan goc
    if ($hasPowerRec) { Restore-PowerScheme -Guid $powerGuid }

    # 4d) fsutil disablelastaccess goc
    if ($hasFsRec) { Restore-DisableLastAccessValue -Value $fsLastAccess }

    # 4e) bcdedit disabledynamictick goc
    if ($hasBcdRec) { Restore-DynamicTickState -State $bcdState }

    # 5) OneDrive: chi khi backup tu Insane va OneDrive thuc su dang thieu tren may
    if ($manifestPresets -contains 'Insane') {
        $odExe = Join-Path $env:LOCALAPPDATA 'Microsoft\OneDrive\OneDrive.exe'
        if (-not (Test-Path $odExe)) {
            $odSetup = $null
            foreach ($cand in @("$env:SystemRoot\SysWOW64\OneDriveSetup.exe", "$env:SystemRoot\System32\OneDriveSetup.exe")) {
                if (Test-Path $cand) { $odSetup = $cand; break }
            }
            if ($Script:IsDryRun) {
                if ($odSetup) { Write-Log "WOULD RUN cai lai OneDrive tu: $odSetup" }
                else { Write-Log 'WOULD CANH BAO: OneDrive dang thieu va khong tim thay OneDriveSetup de cai lai.' }
            }
            elseif ($odSetup) {
                try {
                    $odRestoreProc = Start-Process -FilePath $odSetup -PassThru -NoNewWindow -ErrorAction Stop
                    $odRestoreProc.WaitForExit()
                    if ($odRestoreProc.ExitCode -ne 0) { throw "OneDriveSetup tra exit code $($odRestoreProc.ExitCode)" }
                    Write-Log 'Da cai lai OneDrive tu OneDriveSetup co san tren may.' 'Success'
                }
                catch { Write-Log ("Cai lai OneDrive that bai: {0}" -f $_.Exception.Message) 'Warn' }
            }
            else {
                Write-Log 'OneDrive dang thieu va khong tim thay OneDriveSetup.exe - hay tai OneDriveSetup tu Microsoft roi cai thu cong.' 'Warn'
            }
        }
    }

    # 6) Appx: sinh script cai lai (best-effort, noi ro gioi han). DryRun KHONG ghi file.
    if ($Script:IsDryRun) {
        Write-Log "WOULD GENERATE Restore-Appx.ps1 tai $appxOutDir ($($mergedRemoved.Count) app da go) - DryRun khong ghi file."
    }
    else {
        New-AppxRestoreScript -BackupDir $appxOutDir -Removed $mergedRemoved
        Write-Log "Da sinh script cai lai Appx: $(Join-Path $appxOutDir 'Restore-Appx.ps1') ($($mergedRemoved.Count) app da go)"
    }
    Write-Log 'Luu y: Appx khong tu khoi phuc 100% bang script. Neu can khoi phuc tuyet doi, dung System Restore (rstrui.exe) va chon moc Win11Debloat gan nhat truoc khi chay.' 'Warn'
    Write-Log 'Luu y: OneDrive chi duoc cai lai tu dong khi may con san OneDriveSetup.exe (xem buoc 5 o tren); neu khong co, hay tai OneDriveSetup tu Microsoft hoac dung Restore Point cua Windows.' 'Warn'
    Write-Log '===== RESTORE HOAN TAT - nen khoi dong lai may =====' 'Success'
}

# =====================================================================
# GUI (WinForms) - kieu WinUtil: tab + checkbox + Apply/Restore
# =====================================================================
$Script:Gui = $null
$Script:GuiDataAppx = @()
$Script:GuiDataRegistry = @()
$Script:GuiDataServices = @()
$Script:GuiDataGaming = @()
$Script:GuiBusy = $false

function Get-CheckedData {
    param(
        [System.Windows.Forms.CheckedListBox]$List,
        [array]$Data
    )
    $result = @()
    for ($i = 0; $i -lt $List.Items.Count; $i++) {
        if ($List.GetItemChecked($i) -and $i -lt $Data.Count) {
            $result += $Data[$i]
        }
    }
    return $result
}

function Refresh-GuiLists {
    $gui = $Script:Gui
    if (-not $gui) { return }
    $presetName = [string]$gui.ComboPreset.SelectedItem
    $level = Get-PresetLevel -PresetName $presetName

    $gui.ListAppx.Items.Clear()
    $Script:GuiDataAppx = @($Script:AppxTweaks)
    for ($i = 0; $i -lt $Script:GuiDataAppx.Count; $i++) {
        $it = $Script:GuiDataAppx[$i]
        [void]$gui.ListAppx.Items.Add("[$($it.MinLevel)] $($it.Pattern) - $($it.Description)")
        if ($it.MinLevel -le $level) { $gui.ListAppx.SetItemChecked($i, $true) }
    }

    $gui.ListRegistry.Items.Clear()
    $Script:GuiDataRegistry = @($Script:RegistryTweaks | Where-Object { $_.Category -ne 'Gaming' })
    for ($i = 0; $i -lt $Script:GuiDataRegistry.Count; $i++) {
        $it = $Script:GuiDataRegistry[$i]
        [void]$gui.ListRegistry.Items.Add("[$($it.MinLevel)] [$($it.Category)] $($it.Name) - $($it.Description)")
        if ($it.MinLevel -le $level) { $gui.ListRegistry.SetItemChecked($i, $true) }
    }

    $gui.ListServices.Items.Clear()
    $resolved = Resolve-PresetSelection -PresetName $presetName
    $Script:GuiDataServices = @($resolved.Services)
    for ($i = 0; $i -lt $Script:GuiDataServices.Count; $i++) {
        $it = $Script:GuiDataServices[$i]
        [void]$gui.ListServices.Items.Add("$($it.Name) = $($it.StartupType) - $($it.Description)")
        $gui.ListServices.SetItemChecked($i, $true)
    }

    $gui.ListGaming.Items.Clear()
    $gamingData = @()
    foreach ($it in ($Script:RegistryTweaks | Where-Object { $_.Category -eq 'Gaming' })) {
        $gamingData += @{ Kind = 'Registry'; Item = $it }
    }
    foreach ($it in $Script:CommandTweaks) {
        $gamingData += @{ Kind = 'Command'; Item = $it }
    }
    foreach ($it in $Script:ScheduledTaskTweaks) {
        $gamingData += @{ Kind = 'Task'; Item = $it }
    }
    $Script:GuiDataGaming = @($gamingData)
    for ($i = 0; $i -lt $Script:GuiDataGaming.Count; $i++) {
        $it = $Script:GuiDataGaming[$i].Item
        $kind = $Script:GuiDataGaming[$i].Kind
        [void]$gui.ListGaming.Items.Add("[$($it.MinLevel)] [$kind] $($it.Description)")
        if ($it.MinLevel -le $level) { $gui.ListGaming.SetItemChecked($i, $true) }
    }
}

function Invoke-GuiApply {
    $gui = $Script:Gui
    if ($Script:GuiBusy) { Write-Log 'Dang co thao tac khac chay (Apply/Restore) - bo qua.' 'Warn'; return }
    $presetName = [string]$gui.ComboPreset.SelectedItem
    $level = Get-PresetLevel -PresetName $presetName

    $Script:IsDryRun = $gui.ChkDryRun.Checked
    $Script:DnsFlag = $gui.ChkDns.Checked
    $Script:SkipRestorePointFlag = -not $gui.ChkRestorePoint.Checked

    $appxSel = @(Get-CheckedData -List $gui.ListAppx -Data $Script:GuiDataAppx)
    $regSel = @(Get-CheckedData -List $gui.ListRegistry -Data $Script:GuiDataRegistry)
    $svcSel = @(Get-CheckedData -List $gui.ListServices -Data $Script:GuiDataServices)
    $gamingSel = @(Get-CheckedData -List $gui.ListGaming -Data $Script:GuiDataGaming)

    $cmdSel = @()
    $taskSel = @()
    foreach ($g in $gamingSel) {
        if ($g.Kind -eq 'Registry') { $regSel += $g.Item }
        elseif ($g.Kind -eq 'Command') { $cmdSel += $g.Item }
        elseif ($g.Kind -eq 'Task') { $taskSel += $g.Item }
    }

    $selection = @{
        Appx = $appxSel
        Registry = @($regSel)
        Services = $svcSel
        ScheduledTasks = $taskSel
        Commands = @($cmdSel)
    }

    # Bat buoc xac nhan kep neu co BAT KY muc Insane nao duoc tick (ke ca tick tay o preset thap hon)
    $allSelected = @($appxSel) + @($regSel) + @($svcSel) + @($cmdSel) + @($taskSel)
    $hasInsaneItems = (@($allSelected | Where-Object { $_.MinLevel -ge 4 }).Count -gt 0)
    if ($hasInsaneItems -and -not $Script:IsDryRun) {
        $r1 = [System.Windows.Forms.MessageBox]::Show(
            "CANH BAO INSANE:`n`n- Tat Windows Update, Defender, Microsoft Store, Xbox app, Game Bar`n- Go OneDrive, tat Print Spooler (khong in duoc)`n- May co the mat Pan Game Pass va mot so tinh nang Windows`n`nBan chac chan muon tiep tuc?", 'Xac nhan INSANE (1/2)',
            [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($r1 -ne [System.Windows.Forms.DialogResult]::Yes) { Write-Log 'Da huy preset Insane.' 'Warn'; return }
        $r2 = [System.Windows.Forms.MessageBox]::Show(
            "Xac nhan lan cuoi: script da tao Restore Point + backup truoc khi chay, nhung INSANE van co the lam hong tinh nang sau reboot.`n`nNhan Yes de chay, No de dung lai.", 'Xac nhan INSANE (2/2)',
            [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Stop)
        if ($r2 -ne [System.Windows.Forms.DialogResult]::Yes) { Write-Log 'Da huy preset Insane o xac nhan 2.' 'Warn'; return }
    }

    $Script:GuiBusy = $true
    $gui.BtnApply.Enabled = $false
    $gui.BtnRestore.Enabled = $false
    $gui.ComboPreset.Enabled = $false
    $gui.Form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    $gui.Progress.Style = [System.Windows.Forms.ProgressBarStyle]::Marquee
    try {
        Invoke-DebloatRun -Selection $selection -PresetName $presetName | Out-Null
        if ($Script:IsDryRun) {
            [System.Windows.Forms.MessageBox]::Show('Dry-Run xong. Khong co gi thay doi. Bo tick Dry-Run roi nhan AP DUNG de chay that.', 'Win11 Extreme Debloat', 'OK', 'Information') | Out-Null
        }
        else {
            [System.Windows.Forms.MessageBox]::Show('Hoan tat! Hay khoi dong lai may de thay doi co hieu luc. Neu co loi, nhan nut Restore trong cua so nay.', 'Win11 Extreme Debloat', 'OK', 'Information') | Out-Null
        }
    }
    catch {
        Write-Log ("Loi khi chay: {0}" -f $_.Exception.Message) 'Error'
        [System.Windows.Forms.MessageBox]::Show("Co loi xay ra:`n$($_.Exception.Message)`n`nXem log o thu muc nay va file Win11Debloat-Log tren Desktop.", 'Loi', 'OK', 'Error') | Out-Null
    }
    finally {
        $gui.Progress.Style = [System.Windows.Forms.ProgressBarStyle]::Continuous
        $gui.Progress.Value = 100
        $gui.Form.Cursor = [System.Windows.Forms.Cursors]::Default
        $gui.BtnApply.Enabled = $true
        $gui.BtnRestore.Enabled = $true
        $gui.ComboPreset.Enabled = $true
        $Script:GuiBusy = $false
    }
}

function Invoke-GuiRestore {
    $gui = $Script:Gui
    if ($Script:GuiBusy) { Write-Log 'Dang co thao tac khac chay (Apply/Restore) - bo qua.' 'Warn'; return }
    $folders = @(Get-BackupFolders)
    if ($folders.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show('Chua co backup nao. Backup se duoc tao tu dong trong lan chay AP DUNG dau tien (khong phai Dry-Run).', 'Khong co backup', 'OK', 'Warning') | Out-Null
        return
    }
    $r = [System.Windows.Forms.MessageBox]::Show("Khoi phuc MAC DINH tu $($folders.Count) thu muc backup (hop nhat): moi muc (registry, service, scheduled tasks, power plan, DNS...) se ve trang thai goc SOM NHAT tung duoc ghi nhan.`n`nTiep tuc?", 'Xac nhan Restore', 'YesNo', 'Question')
    if ($r -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $Script:IsDryRun = $gui.ChkDryRun.Checked
    $Script:GuiBusy = $true
    try { Restore-Backup -Aggregate } catch { Write-Log ("Restore loi: {0}" -f $_.Exception.Message) 'Error' }
    finally { $Script:GuiBusy = $false }
}

function Show-DebloatGui {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()

    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'Win11 Extreme Debloat - Gaming & Performance'
    $form.Size = New-Object System.Drawing.Size(940, 700)
    $form.MinimumSize = New-Object System.Drawing.Size(860, 600)
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
    $form.Font = New-Object System.Drawing.Font('Segoe UI', 9)

    $gui = @{
        Form = $form
        ComboPreset = $null; ChkDryRun = $null; ChkRestorePoint = $null; ChkDns = $null
        BtnApply = $null; BtnRestore = $null; ListAppx = $null; ListRegistry = $null
        ListServices = $null; ListGaming = $null; TxtLog = $null; Progress = $null
    }
    $Script:Gui = $gui

    $Script:GuiLogCallback = {
        param($line)
        $txt = $Script:Gui.TxtLog
        if ($null -ne $txt) {
            $txt.AppendText("`r`n" + $line)
            $txt.SelectionStart = $txt.TextLength
            $txt.ScrollToCaret()
            [System.Windows.Forms.Application]::DoEvents()
        }
    }

    # TabControl (dock Fill, them truoc)
    $tabs = New-Object System.Windows.Forms.TabControl
    $tabs.Dock = [System.Windows.Forms.DockStyle]::Fill
    $form.Controls.Add($tabs)

    # Log panel (dock Bottom)
    $logPanel = New-Object System.Windows.Forms.Panel
    $logPanel.Dock = [System.Windows.Forms.DockStyle]::Bottom
    $logPanel.Height = 190
    $form.Controls.Add($logPanel)

    $gui.Progress = New-Object System.Windows.Forms.ProgressBar
    $gui.Progress.Dock = [System.Windows.Forms.DockStyle]::Top
    $gui.Progress.Height = 16
    $logPanel.Controls.Add($gui.Progress)

    $gui.TxtLog = New-Object System.Windows.Forms.TextBox
    $gui.TxtLog.Dock = [System.Windows.Forms.DockStyle]::Fill
    $gui.TxtLog.Multiline = $true
    $gui.TxtLog.ReadOnly = $true
    $gui.TxtLog.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical
    $gui.TxtLog.WordWrap = $false
    $gui.TxtLog.BackColor = [System.Drawing.Color]::Black
    $gui.TxtLog.ForeColor = [System.Drawing.Color]::LimeGreen
    $gui.TxtLog.Font = New-Object System.Drawing.Font('Consolas', 9)
    $logPanel.Controls.Add($gui.TxtLog)

    # Top panel (dock Top)
    $top = New-Object System.Windows.Forms.Panel
    $top.Dock = [System.Windows.Forms.DockStyle]::Top
    $top.Height = 76
    $top.BackColor = [System.Drawing.Color]::White
    $form.Controls.Add($top)

    $lblPreset = New-Object System.Windows.Forms.Label
    $lblPreset.Text = 'Preset (doi se tick lai cac muc ben duoi):'
    $lblPreset.Location = New-Object System.Drawing.Point(12, 8)
    $lblPreset.AutoSize = $true
    $top.Controls.Add($lblPreset)

    $gui.ComboPreset = New-Object System.Windows.Forms.ComboBox
    $gui.ComboPreset.Location = New-Object System.Drawing.Point(12, 34)
    $gui.ComboPreset.Width = 150
    $gui.ComboPreset.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
    foreach ($name in $Script:PresetLevels.Keys) { [void]$gui.ComboPreset.Items.Add($name) }
    $gui.ComboPreset.SelectedItem = 'Extreme'
    $top.Controls.Add($gui.ComboPreset)

    $gui.ChkDryRun = New-Object System.Windows.Forms.CheckBox
    $gui.ChkDryRun.Text = 'Xem truoc (Dry-Run)'
    $gui.ChkDryRun.Location = New-Object System.Drawing.Point(178, 36)
    $gui.ChkDryRun.AutoSize = $true
    $top.Controls.Add($gui.ChkDryRun)

    $gui.ChkRestorePoint = New-Object System.Windows.Forms.CheckBox
    $gui.ChkRestorePoint.Text = 'Tao Restore Point'
    $gui.ChkRestorePoint.Checked = $true
    $gui.ChkRestorePoint.Location = New-Object System.Drawing.Point(330, 36)
    $gui.ChkRestorePoint.AutoSize = $true
    $top.Controls.Add($gui.ChkRestorePoint)

    $gui.ChkDns = New-Object System.Windows.Forms.CheckBox
    $gui.ChkDns.Text = 'Doi DNS Cloudflare'
    $gui.ChkDns.Location = New-Object System.Drawing.Point(478, 36)
    $gui.ChkDns.AutoSize = $true
    $top.Controls.Add($gui.ChkDns)

    $gui.BtnRestore = New-Object System.Windows.Forms.Button
    $gui.BtnRestore.Text = 'Hoan tac (Restore)'
    $gui.BtnRestore.Location = New-Object System.Drawing.Point(612, 32)
    $gui.BtnRestore.Size = New-Object System.Drawing.Size(140, 32)
    $top.Controls.Add($gui.BtnRestore)

    $gui.BtnApply = New-Object System.Windows.Forms.Button
    $gui.BtnApply.Text = 'AP DUNG'
    $gui.BtnApply.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
    $gui.BtnApply.BackColor = [System.Drawing.Color]::FromArgb(185, 28, 28)
    $gui.BtnApply.ForeColor = [System.Drawing.Color]::White
    $gui.BtnApply.Location = New-Object System.Drawing.Point(762, 14)
    $gui.BtnApply.Size = New-Object System.Drawing.Size(150, 54)
    $top.Controls.Add($gui.BtnApply)

    # Cac tab + checklist
    $tabDebloat = New-Object System.Windows.Forms.TabPage
    $tabDebloat.Text = 'Debloat (go Appx rac)'
    $gui.ListAppx = New-Object System.Windows.Forms.CheckedListBox
    $gui.ListAppx.Dock = [System.Windows.Forms.DockStyle]::Fill
    $gui.ListAppx.CheckOnClick = $true
    $tabDebloat.Controls.Add($gui.ListAppx)
    $tabs.TabPages.Add($tabDebloat)

    $tabTweaks = New-Object System.Windows.Forms.TabPage
    $tabTweaks.Text = 'Tweaks & Privacy'
    $gui.ListRegistry = New-Object System.Windows.Forms.CheckedListBox
    $gui.ListRegistry.Dock = [System.Windows.Forms.DockStyle]::Fill
    $gui.ListRegistry.CheckOnClick = $true
    $tabTweaks.Controls.Add($gui.ListRegistry)
    $tabs.TabPages.Add($tabTweaks)

    $tabServices = New-Object System.Windows.Forms.TabPage
    $tabServices.Text = 'Services'
    $gui.ListServices = New-Object System.Windows.Forms.CheckedListBox
    $gui.ListServices.Dock = [System.Windows.Forms.DockStyle]::Fill
    $gui.ListServices.CheckOnClick = $true
    $tabServices.Controls.Add($gui.ListServices)
    $tabs.TabPages.Add($tabServices)

    $tabGaming = New-Object System.Windows.Forms.TabPage
    $tabGaming.Text = 'Gaming & Lenh he thong'
    $gui.ListGaming = New-Object System.Windows.Forms.CheckedListBox
    $gui.ListGaming.Dock = [System.Windows.Forms.DockStyle]::Fill
    $gui.ListGaming.CheckOnClick = $true
    $tabGaming.Controls.Add($gui.ListGaming)
    $tabs.TabPages.Add($tabGaming)

    $hint = New-Object System.Windows.Forms.Label
    $hint.Text = 'Meo: doi Preset de tick mac dinh - bo tick muc khong muon dung.'
    $hint.Dock = [System.Windows.Forms.DockStyle]::Bottom
    $hint.Height = 20
    $logPanel.Controls.Add($hint)

    $gui.ComboPreset.Add_SelectedIndexChanged({ Refresh-GuiLists })
    $gui.BtnApply.Add_Click({ Invoke-GuiApply })
    $gui.BtnRestore.Add_Click({ Invoke-GuiRestore })
    $form.Add_FormClosed({ $Script:GuiLogCallback = $null })

    Refresh-GuiLists
    Write-Log 'Chao mung den voi Win11 Extreme Debloat! Nguyen tac an toan: (1) De mac dinh tick Tao Restore Point + Dry-Run lan dau. (2) Preset Extreme la manh nhat van dung hang ngay duoc. (3) Insane chi danh cho may test.'
    Write-Log "Preset dang chon: $($gui.ComboPreset.SelectedItem). Tick Dry-Run roi nhan AP DUNG de xem truoc moi thay doi."

    [void]$form.ShowDialog()
}

function Invoke-Main {
    if (Invoke-SelfElevateIfNeeded) { return }
    Initialize-Logging

    if ($Restore) {
        if (-not $Script:IsDryRun -and -not $ForceInsane -and [Environment]::UserInteractive) {
            if ($BackupPath) {
                $confirm = Read-Host "Restore tu backup '$BackupPath'? Go Y de xac nhan"
            }
            else {
                $confirm = Read-Host 'Restore mac dinh: hop nhat MOI backup, moi muc ve trang thai goc som nhat tuong ung. Go Y de xac nhan'
            }
            if ($confirm -ne 'Y' -and $confirm -ne 'y') { Write-Log 'Da huy Restore.' 'Warn'; return }
        }
        try {
            if ($BackupPath) {
                Restore-Backup -BackupPath $BackupPath
            }
            else {
                Restore-Backup -Aggregate
            }
        }
        catch {
            Write-Log ("Restore loi: {0}" -f $_.Exception.Message) 'Error'
        }
        return
    }

    if ($NoGui) {
        if ($Preset -eq 'Insane' -and -not $Script:IsDryRun -and -not $ForceInsane) {
            if (-not [Environment]::UserInteractive) {
                Write-Log 'Preset Insane can xac nhan: them -ForceInsane (chi dung khi ban hieu ro rui ro).' 'Error'
                return
            }
            $typed = Read-Host 'INSANE se tat Windows Update/Defender/Store/Xbox. Go chinh xac INSANE de xac nhan'
            if ($typed -ne 'INSANE') { Write-Log 'Xac nhan khong khop - da dung lai. An toan la tren het.' 'Warn'; return }
        }
        $selection = Resolve-PresetSelection -PresetName $Preset
        Invoke-DebloatRun -Selection $selection -PresetName $Preset | Out-Null
        return
    }

    Show-DebloatGui
}

if (-not $LibraryMode) {
    Invoke-Main
}


