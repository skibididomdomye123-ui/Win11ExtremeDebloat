#Requires -Version 5.1
<#
.SYNOPSIS
    Bo test cho Win11Debloat.ps1: parse, an toan (critical services / protected Appx),
    giai quyet preset, metadata, va DryRun smoke cho ca 4 preset.
    DryRun khong bao gio sua he thong that.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-Win11Debloat.ps1
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-Win11Debloat.ps1 -SkipDryRunSmoke
#>
[CmdletBinding()]
param(
    [switch]$SkipDryRunSmoke
)

$script:Pass = 0
$script:Fail = 0
$script:Failures = @()

function Assert-True {
    param([string]$Name, [bool]$Condition)
    if ($Condition) {
        $script:Pass++
        Write-Host "[PASS] $Name" -ForegroundColor Green
    }
    else {
        $script:Fail++
        $script:Failures += $Name
        Write-Host "[FAIL] $Name" -ForegroundColor Red
    }
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$scriptPath = Join-Path $repoRoot 'Win11Debloat.ps1'

# 1) AST parse (PowerShell 5.1)
$tokens = $null; $parseErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
Assert-True 'AST parse khong co loi' ($parseErrors.Count -eq 0)
if ($parseErrors.Count -gt 0) {
    $parseErrors | ForEach-Object { Write-Host ("  Line {0}: {1}" -f $_.Extent.StartLineNumber, $_.Message) -ForegroundColor Red }
}

# 2) Nap script o che do LibraryMode (khong chay main, khong can Admin)
. $scriptPath -LibraryMode

# 3) Thu bac preset
Assert-True 'Thu bac Safe<Balanced<Extreme<Insane' `
    ((Get-PresetLevel 'Safe') -lt (Get-PresetLevel 'Balanced') -and
     (Get-PresetLevel 'Balanced') -lt (Get-PresetLevel 'Extreme') -and
     (Get-PresetLevel 'Extreme') -lt (Get-PresetLevel 'Insane'))

# 4) Khong preset nao (ke ca Insane) dung toi service cot loi
$insaneSel = Resolve-PresetSelection -PresetName 'Insane'
$badSvc = @($insaneSel.Services | Where-Object { $Script:NeverDisableServices -contains $_.Name })
Assert-True 'Insane khong cham service cot loi (RpcSs, DcomLaunch...)' ($badSvc.Count -eq 0)
$badTable = @($Script:ServiceTweaks | Where-Object { $Script:NeverDisableServices -contains $_.Name })
Assert-True 'Bang du lieu service khong chua service cot loi' ($badTable.Count -eq 0)

# 5) Override resolution: muc cao hon ghi de muc thap hon
$extremeSel = Resolve-PresetSelection -PresetName 'Extreme'
$spoolerExtreme = ($extremeSel.Services | Where-Object { $_.Name -eq 'Spooler' } | Select-Object -First 1).StartupType
$spoolerInsane = ($insaneSel.Services | Where-Object { $_.Name -eq 'Spooler' } | Select-Object -First 1).StartupType
Assert-True 'Spooler: Extreme=Manual, Insane=Disabled (ghi de dung)' ($spoolerExtreme -eq 'Manual' -and $spoolerInsane -eq 'Disabled')
$bitsExtreme = ($extremeSel.Services | Where-Object { $_.Name -eq 'BITS' } | Select-Object -First 1).StartupType
$bitsInsane = ($insaneSel.Services | Where-Object { $_.Name -eq 'BITS' } | Select-Object -First 1).StartupType
Assert-True 'BITS: Extreme=Manual, Insane=Disabled (ghi de dung)' ($bitsExtreme -eq 'Manual' -and $bitsInsane -eq 'Disabled')

# 6) Appx duoc bao ve
Assert-True 'WebView2 runtime luon duoc bao ve (ke ca o Insane co pattern *MicrosoftEdge*)' `
    (Test-IsProtectedAppx -FamilyName 'MicrosoftEdgeWebView2Runtime_12345_x64__8wekyb3d8bbwe')
Assert-True 'VCLibs luon duoc bao ve' `
    (Test-IsProtectedAppx -FamilyName 'Microsoft.VCLibs.140.00_14.0.33519.0_x64__8wekyb3d8bbwe')
Assert-True 'BingNews khong nam trong danh sach bao ve' `
    (-not (Test-IsProtectedAppx -FamilyName 'Microsoft.BingNews_8wekyb3d8bbwe'))

# 7) Metadata day du, MinLevel hop le
$allMetaOk = $true
foreach ($item in @($Script:AppxTweaks) + @($Script:RegistryTweaks) + @($Script:ServiceTweaks) + @($Script:ScheduledTaskTweaks) + @($Script:CommandTweaks)) {
    if ([string]::IsNullOrWhiteSpace([string]$item.Description)) { $allMetaOk = $false }
    if ($item.MinLevel -lt 1 -or $item.MinLevel -gt 4) { $allMetaOk = $false }
}
foreach ($item in $Script:RegistryTweaks) {
    if ([string]::IsNullOrWhiteSpace([string]$item.Path) -or [string]::IsNullOrWhiteSpace([string]$item.Name)) { $allMetaOk = $false }
    if ($item.Type -notin @('DWord', 'String')) { $allMetaOk = $false }
}
foreach ($item in $Script:ServiceTweaks) {
    if ($item.StartupType -notin @('Disabled', 'Manual', 'Automatic')) { $allMetaOk = $false }
}
foreach ($item in $Script:AppxTweaks) {
    if ([string]::IsNullOrWhiteSpace([string]$item.Pattern)) { $allMetaOk = $false }
}
Assert-True 'Metadata day du (Description, MinLevel 1-4, Type/StartupType hop le)' $allMetaOk

# 8) So luong tang dan theo preset
$safeSel = Resolve-PresetSelection -PresetName 'Safe'
$balSel = Resolve-PresetSelection -PresetName 'Balanced'
Assert-True 'Appx count tang dan Safe<Balanced<Extreme<Insane' `
    ($safeSel.Appx.Count -lt $balSel.Appx.Count -and $balSel.Appx.Count -lt $extremeSel.Appx.Count -and $extremeSel.Appx.Count -lt $insaneSel.Appx.Count)
Assert-True 'Registry count tang dan Safe<Balanced<Extreme' `
    ($safeSel.Registry.Count -lt $balSel.Registry.Count -and $balSel.Registry.Count -lt $extremeSel.Registry.Count)
Assert-True 'Services count tang dan Balanced<Extreme<Insane' `
    ($balSel.Services.Count -lt $extremeSel.Services.Count -and $extremeSel.Services.Count -lt $insaneSel.Services.Count)
Write-Host ("  Counts -> Safe(Appx={0} Reg={1} Svc={2} Cmd={3}) Balanced(Appx={4} Reg={5} Svc={6}) Extreme(Appx={7} Reg={8} Svc={9}) Insane(Appx={10} Reg={11} Svc={12} Cmd={13})" -f
    $safeSel.Appx.Count, $safeSel.Registry.Count, $safeSel.Services.Count, $safeSel.Commands.Count,
    $balSel.Appx.Count, $balSel.Registry.Count, $balSel.Services.Count,
    $extremeSel.Appx.Count, $extremeSel.Registry.Count, $extremeSel.Services.Count,
    $insaneSel.Appx.Count, $insaneSel.Registry.Count, $insaneSel.Services.Count, $insaneSel.Commands.Count)

# 9) DryRun smoke: chay that script o che do xem truoc cho ca 4 preset, khong sua he thong
if (-not $SkipDryRunSmoke) {
    $psExe = 'powershell.exe'
    foreach ($p in @('Safe', 'Balanced', 'Extreme', 'Insane')) {
        $out = & $psExe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -NoGui -DryRun -Preset $p -ForceInsane 2>&1 | Out-String
        $code = $LASTEXITCODE
        $hasWould = $out -match 'WOULD'
        Assert-True "DryRun preset $p exit 0 va co thay doi xem truoc (WOULD)" ($code -eq 0 -and $hasWould)
        if ($code -ne 0) { Write-Host $out -ForegroundColor Red }
    }
}
else {
    Write-Host '[SKIP] DryRun smoke (da truyen -SkipDryRunSmoke)' -ForegroundColor Yellow
}

# 10) Che do in-memory nhu irm | iex (khong co file .ps1 tren dia)
Assert-True 'SourceUrl tro den raw.githubusercontent.com dung repo' `
    ($Script:SourceUrl -like 'https://raw.githubusercontent.com/skibididomdomye123-ui/Win11ExtremeDebloat/*')
$inMemCmd = Get-InMemoryElevatedCommand
Assert-True 'Lenh tu nang quyen in-memory dung dang irm <url> | iex' `
    (($inMemCmd -like 'irm *') -and ($inMemCmd -like '*| iex') -and ($inMemCmd -match [regex]::Escape($Script:SourceUrl)))
$inMemOk = $true
try {
    # Chay in-memory trong TIEN TRINH CON rieng de khong lam ban scope cua test ($Script:IsDryRun/BoundParams...)
    $childCode = "`$code=[string](Get-Content -Path '$scriptPath' -Raw -Encoding UTF8); & ([scriptblock]::Create(`$code)) -NoGui -DryRun -Preset Safe -ForceInsane *>`$null"
    $enc = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($childCode))
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -EncodedCommand $enc *>$null
    if ($LASTEXITCODE -ne 0) { $inMemOk = $false }
}
catch {
    $inMemOk = $false
    Write-Host ("  In-memory DryRun loi: {0}" -f $_.Exception.Message) -ForegroundColor Red
}
Assert-True 'In-memory (irm | iex) DryRun Safe chay duoc qua scriptblock' $inMemOk

# 11) Hoi quy tu review patched v1.0.1
Assert-True 'DWORD hex 0xFFFFFFFF -> -1' ((ConvertTo-RegistryValue -Value '0xFFFFFFFF' -Type 'DWord') -eq -1)
Assert-True 'DWORD chuoi 4294967295 -> -1 khong overflow' ((ConvertTo-RegistryValue -Value '4294967295' -Type 'DWord') -eq -1)
Assert-True 'DWORD chuoi -1 -> -1' ((ConvertTo-RegistryValue -Value '-1' -Type 'DWord') -eq -1)
Assert-True 'DWORD 10 -> 10' ((ConvertTo-RegistryValue -Value '10' -Type 'DWord') -eq 10)

$scratchBase = 'HKCU:\Software\Win11DebloatPatchTest'
try {
    if (Test-Path $scratchBase) { Remove-Item $scratchBase -Recurse -Force }
    $sub = "$scratchBase\InprocServer32"
    New-Item -Path $sub -Force | Out-Null
    New-ItemProperty -Path $sub -Name '(Default)' -Value '' -PropertyType String -Force | Out-Null
    Remove-RegistryValueSafe -Path $sub -Name '(Default)' -KeyExisted $false
    Assert-True 'Restore (Default) khi key khong ton tai truoc: xoa ca key' (-not (Test-Path $sub))

    New-Item -Path $sub -Force | Out-Null
    New-ItemProperty -Path $sub -Name 'Keep' -Value 123 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $sub -Name '(Default)' -Value 'x' -PropertyType String -Force | Out-Null
    Remove-RegistryValueSafe -Path $sub -Name '(Default)' -KeyExisted $true
    Assert-True 'Restore (Default) khi key da ton tai: key + value khac giu nguyen' `
        ((Test-Path $sub) -and ((Get-ItemProperty -Path $sub).Keep -eq 123))
    Assert-True 'Restore (Default) khi key da ton tai: chi xoa gia tri mac dinh' `
        ($null -eq (Get-Item -Path $sub).GetValue(''))
}
catch {
    Write-Output ("  Registry (Default) loi: {0}" -f $_.Exception.Message)
    Assert-True 'Registry (Default) restore khong loi' $false
}
finally {
    if (Test-Path $scratchBase) { Remove-Item $scratchBase -Recurse -Force }
}

$scriptTextNow = [string](Get-Content -Path $scriptPath -Raw -Encoding UTF8)
Assert-True 'Hint gan vao logPanel thay vi TabControl' `
    (($scriptTextNow -match [regex]::Escape('$logPanel.Controls.Add($hint)')) -and ($scriptTextNow -notmatch [regex]::Escape('$tabs.Controls.Add($hint)')))

$tmpDir = Join-Path $env:TEMP ('Win11DebloatTest-' + [guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null
    $sampleRemoved = @(
        @{ Name = 'Microsoft.BingNews'; DisplayName = 'News'; PackageFullName = 'Microsoft.BingNews_1.0_x64__8wekyb3d8bbwe' },
        @{ Name = 'Microsoft.GamingApp'; DisplayName = 'Microsoft.GamingApp'; PackageFullName = 'Microsoft.GamingApp_1.0_x64__8wekyb3d8bbwe' }
    )
    New-AppxRestoreScript -BackupDir $tmpDir -Removed $sampleRemoved
    $gen = [string](Get-Content -Path (Join-Path $tmpDir 'Restore-Appx.ps1') -Raw -Encoding UTF8)
    Assert-True 'Restore-Appx co buoc dang ky lai tu dia (Add-AppxPackage -Register)' ($gen -match 'Add-AppxPackage -DisableDevelopmentMode -Register')
    Assert-True 'Restore-Appx tim manifest trong WindowsApps' ($gen -match 'WindowsApps')
    Assert-True 'Restore-Appx map ten noi bo sang ten hien thi tren Store' ($gen -match [regex]::Escape("'Microsoft.GamingApp' = 'Xbox'"))
    Assert-True 'Restore-Appx fallback winget theo bien display' ($gen -match 'winget install --name \$display')
}
catch {
    Write-Output ("  Sinh Restore-Appx loi: {0}" -f $_.Exception.Message)
    Assert-True 'Sinh Restore-Appx khong loi' $false
}
finally {
    if (Test-Path $tmpDir) { Remove-Item $tmpDir -Recurse -Force }
}

# 12) Hoi quy review vong 2 (v1.0.2): JSON array tren PS 5.1, BoundParams, du lieu tweak, baseline
$jsonTmp = Join-Path $env:TEMP ('Win11DebloatJsonTest-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    Set-Content -Path $jsonTmp -Value '[]' -Encoding UTF8
    Assert-True 'Read-JsonArrayFile: [] -> 0 phan tu' ((@(Read-JsonArrayFile -Path $jsonTmp)).Count -eq 0)
    Set-Content -Path $jsonTmp -Value '{"Name":"A"}' -Encoding UTF8
    $one = @(Read-JsonArrayFile -Path $jsonTmp)
    Assert-True 'Read-JsonArrayFile: 1 object -> 1 phan tu dung ten' ($one.Count -eq 1 -and $one[0].Name -eq 'A')
    Set-Content -Path $jsonTmp -Value '[{"Name":"A"},{"Name":"B"}]' -Encoding UTF8
    $two = @(Read-JsonArrayFile -Path $jsonTmp)
    Assert-True 'Read-JsonArrayFile: 2 phan tu khong bi gom thanh 1' ($two.Count -eq 2 -and (@($two | ForEach-Object { $_.Name }) -join ',' -eq 'A,B'))
    Set-Content -Path $jsonTmp -Value '[{"Name":"A"},{"Name":"B"},{"Name":"C"}]' -Encoding UTF8
    Assert-True 'Read-JsonArrayFile: 3 phan tu -> 3' ((@(Read-JsonArrayFile -Path $jsonTmp)).Count -eq 3)
}
finally {
    if (Test-Path $jsonTmp) { Remove-Item $jsonTmp -Force }
}

# Section 10 chay scriptblock trong cung scope nen da ghi de BoundParams - nap lai script de chup lai sach se truoc khi kiem tra
. $scriptPath -LibraryMode -Preset Balanced
Assert-True 'BoundParams duoc chup tai top-level (PSBoundParameters cua script)' (($Script:BoundParams.ContainsKey('LibraryMode')) -and ($Script:BoundParams['Preset'] -eq 'Balanced'))
$oldBound = $Script:BoundParams
try {
    $Script:BoundParams = @{ Preset = 'Balanced'; Restore = [switch]$true; NoGui = [switch]$false; BackupPath = 'C:\Back ups\x' }
    $elevArgs = @(Get-ElevatedFileArgumentList)
    Assert-True 'Elevate file-mode giu -Preset Balanced' ((($elevArgs -join ' ') -match '-Preset') -and (($elevArgs -join ' ') -match 'Balanced'))
    Assert-True 'Elevate file-mode giu -Restore, khong kem switch false' (($elevArgs -contains '-Restore') -and ($elevArgs -notcontains '-NoGui'))
    $inMem = Get-InMemoryElevatedCommand
    Assert-True 'Elevate in-memory giu tham so qua scriptblock' (($inMem -match 'scriptblock') -and ($inMem -match [regex]::Escape("-Preset 'Balanced'")) -and ($inMem -match '-Restore'))
}
finally {
    $Script:BoundParams = $oldBound
}

$teamsItem = $Script:AppxTweaks | Where-Object { $_.Pattern -eq '*MSTeams*' } | Select-Object -First 1
Assert-True 'Teams: chi o Extreme (3) va mo ta canh bao dung cong ty' ($teamsItem.MinLevel -eq 3 -and $teamsItem.Description -match 'cong ty')
$endTaskItem = $Script:RegistryTweaks | Where-Object { $_.Name -eq 'TaskbarEndTask' } | Select-Object -First 1
Assert-True 'TaskbarEndTask dung duoi TaskbarDeveloperSettings' ($endTaskItem.Path -like '*Advanced\TaskbarDeveloperSettings')
$mouseOk = $true
foreach ($mn in @('MouseSpeed', 'MouseThreshold1', 'MouseThreshold2')) {
    $mi = $Script:RegistryTweaks | Where-Object { $_.Name -eq $mn } | Select-Object -First 1
    if ($mi.Type -ne 'String') { $mouseOk = $false }
}
Assert-True 'MouseSpeed/Threshold la String nhu Windows dung' $mouseOk
$gpuItem = $Script:RegistryTweaks | Where-Object { $_.Name -eq 'GPU Priority' } | Select-Object -First 1
Assert-True 'GPU Priority la DWord' ($gpuItem.Type -eq 'DWord')
$xboxGamingOverlay = $Script:AppxTweaks | Where-Object { $_.Pattern -eq '*XboxGamingOverlay*' } | Select-Object -First 1
Assert-True 'Co pattern XboxGamingOverlay (Win11 hien tai) o Insane' ($null -ne $xboxGamingOverlay -and $xboxGamingOverlay.MinLevel -eq 4)

$baseRoot = Join-Path $env:TEMP ('Win11DebloatBaselineTest-' + [guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Path $baseRoot -Force | Out-Null
    $oldDir = Join-Path $baseRoot '20260101-000000-Balanced'; New-Item -ItemType Directory -Path $oldDir -Force | Out-Null
    $baseDir = Join-Path $baseRoot '20260102-000000-Extreme'; New-Item -ItemType Directory -Path $baseDir -Force | Out-Null
    $newDir = Join-Path $baseRoot '20260103-000000-Extreme'; New-Item -ItemType Directory -Path $newDir -Force | Out-Null
    Set-Content -Path (Join-Path $oldDir 'manifest.json') -Value '{"IsBaseline":false}' -Encoding UTF8
    Set-Content -Path (Join-Path $baseDir 'manifest.json') -Value '{"IsBaseline":true}' -Encoding UTF8
    Set-Content -Path (Join-Path $newDir 'manifest.json') -Value '{"IsBaseline":false}' -Encoding UTF8
    (Get-Item $oldDir).LastWriteTime = (Get-Date).AddDays(-3)
    (Get-Item $baseDir).LastWriteTime = (Get-Date).AddDays(-2)
    (Get-Item $newDir).LastWriteTime = (Get-Date).AddDays(-1)
    Assert-True 'Restore mac dinh tro ve BASELINE thay vi backup moi nhat' ((Get-DefaultRestoreBackup -Root $baseRoot) -eq $baseDir)
    Assert-True 'Get-LatestBackup van lay thu muc moi nhat' ((Get-LatestBackup -Root $baseRoot) -eq $newDir)
}
finally {
    if (Test-Path $baseRoot) { Remove-Item $baseRoot -Recurse -Force }
}

# 13) Vong Applying -> Restore that tren registry nhap HKCU (bat loi JSON/restore neu con)
$roundRoot = 'HKCU:\Software\Win11DebloatRoundTripTest'
$roundBackupDir = $null
# Dam bao khong dinh DryRun tu cac section truoc (in-memory gio chay o tien trinh con, day chi la chot an toan)
$Script:IsDryRun = $false
try {
    if (Test-Path $roundRoot) { Remove-Item $roundRoot -Recurse -Force }
    $rk1 = "$roundRoot\Client"
    $rk2 = "$roundRoot\InprocServer32"
    New-Item -Path $rk1 -Force | Out-Null
    New-ItemProperty -Path $rk1 -Name 'OrigVal' -Value 42 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $rk1 -Name '(Default)' -Value 'orig' -PropertyType String -Force | Out-Null
    New-ItemProperty -Path $rk1 -Name 'StringVal' -Value '5' -PropertyType String -Force | Out-Null
    $roundSelection = @{
        Appx = @()
        Registry = @(
            @{ Path = $rk1; Name = 'OrigVal'; Value = 99; Type = 'DWord'; MinLevel = 1; Category = 'Privacy'; Description = 'roundtrip' },
            @{ Path = $rk1; Name = 'NewVal'; Value = 7; Type = 'DWord'; MinLevel = 1; Category = 'Privacy'; Description = 'roundtrip' },
            @{ Path = $rk1; Name = '(Default)'; Value = 'changed'; Type = 'String'; MinLevel = 1; Category = 'Explorer'; Description = 'roundtrip' },
            @{ Path = $rk2; Name = '(Default)'; Value = ''; Type = 'String'; MinLevel = 1; Category = 'Explorer'; Description = 'roundtrip' },
            @{ Path = $rk1; Name = 'StringVal'; Value = 0; Type = 'DWord'; MinLevel = 1; Category = 'Privacy'; Description = 'roundtrip lech kieu goc' }
        )
        Services = @()
        ScheduledTasks = @()
        Commands = @()
    }
    $roundBackupDir = New-BackupSet -Selection $roundSelection -PresetName 'TestRoundTrip'
    Invoke-RegistryTweaksApply -Selection $roundSelection
    $appliedProps = Get-ItemProperty -Path $rk1
    Assert-True 'RoundTrip sau Apply: OrigVal=99, NewVal=7, key2 da tao' `
        (($appliedProps.OrigVal -eq 99) -and ($appliedProps.NewVal -eq 7) -and (Test-Path $rk2))
    Restore-Backup -BackupPath $roundBackupDir
    $restoredProps = Get-ItemProperty -Path $rk1
    Assert-True 'RoundTrip sau Restore: OrigVal tro ve 42' ($restoredProps.OrigVal -eq 42)
    Assert-True 'RoundTrip sau Restore: NewVal bi xoa' ($restoredProps.PSObject.Properties.Name -notcontains 'NewVal')
    Assert-True 'RoundTrip sau Restore: (Default) tro ve orig' (((Get-Item -Path $rk1).GetValue('')) -eq 'orig')
    Assert-True 'RoundTrip sau Restore: key2 khong ton tai truoc do bi xoa ca key' (-not (Test-Path $rk2))
    Assert-True 'RoundTrip sau Restore: StringVal tro ve dung kieu String gia tri 5' `
        (((Get-Item -Path $rk1).GetValueKind('StringVal') -eq 'String') -and ((Get-ItemProperty -Path $rk1).StringVal -eq '5'))
    $genPath = Join-Path $roundBackupDir 'Restore-Appx.ps1'
    if (Test-Path $genPath) { Remove-Item $genPath -Force }
    $Script:IsDryRun = $true
    Restore-Backup -BackupPath $roundBackupDir
    $Script:IsDryRun = $false
    Assert-True 'DryRun Restore khong ghi Restore-Appx.ps1' (-not (Test-Path $genPath))
}
catch {
    Write-Output ("  RoundTrip loi: {0}" -f $_.Exception.Message)
    Assert-True 'RoundTrip Apply->Restore khong loi' $false
}
finally {
    if (Test-Path $roundRoot) { Remove-Item $roundRoot -Recurse -Force }
    if ($roundBackupDir -and (Test-Path $roundBackupDir)) { Remove-Item $roundBackupDir -Recurse -Force }
}

# 14) Restore hop nhat (aggregate): moi muc lay trang thai goc SOM NHAT trong moi backup
$aggRoot = Join-Path $env:TEMP ('Win11DebloatAggregateTest-' + [guid]::NewGuid().ToString('N'))
$aggKey = 'HKCU:\Software\Win11DebloatAggregateTest'
$aggA = Join-Path $aggRoot '20260101-000000-Safe'
$aggB = Join-Path $aggRoot '20260102-000000-Extreme'
try {
    New-Item -ItemType Directory -Path $aggA -Force | Out-Null
    New-Item -ItemType Directory -Path $aggB -Force | Out-Null
    @{ Preset = 'Safe'; IsBaseline = $true } | ConvertTo-Json | Set-Content -Path (Join-Path $aggA 'manifest.json') -Encoding UTF8
    @{ Preset = 'Extreme'; IsBaseline = $false } | ConvertTo-Json | Set-Content -Path (Join-Path $aggB 'manifest.json') -Encoding UTF8
    $regA = @(
        @{ Path = $aggKey; Name = 'OrigVal'; Type = 'DWord'; Existed = $true; KeyExisted = $true; OriginalType = 'DWord'; Value = '42' },
        @{ Path = $aggKey; Name = 'OnlyA'; Type = 'DWord'; Existed = $true; KeyExisted = $true; OriginalType = 'DWord'; Value = '111' }
    )
    $regB = @(
        @{ Path = $aggKey; Name = 'OrigVal'; Type = 'DWord'; Existed = $true; KeyExisted = $true; OriginalType = 'DWord'; Value = '99' },
        @{ Path = $aggKey; Name = 'OnlyB'; Type = 'DWord'; Existed = $true; KeyExisted = $true; OriginalType = 'DWord'; Value = '222' }
    )
    $regA | ConvertTo-Json -Depth 4 | Set-Content -Path (Join-Path $aggA 'registry-original-values.json') -Encoding UTF8
    $regB | ConvertTo-Json -Depth 4 | Set-Content -Path (Join-Path $aggB 'registry-original-values.json') -Encoding UTF8
    @(@{ Name = 'Win11DebloatFakeSvc'; Existed = $true; StartMode = 'Auto'; State = 'Stopped' }) |
        ConvertTo-Json -Depth 4 | Set-Content -Path (Join-Path $aggA 'services-backup.json') -Encoding UTF8
    @(@{ Name = 'AppA'; DisplayName = 'App A'; PackageFullName = 'AppA_1.0_x64__fake' }) |
        ConvertTo-Json -Depth 4 | Set-Content -Path (Join-Path $aggA 'removed-appx.json') -Encoding UTF8
    @(@{ Name = 'AppB'; DisplayName = 'App B'; PackageFullName = 'AppB_2.0_x64__fake' }) |
        ConvertTo-Json -Depth 4 | Set-Content -Path (Join-Path $aggB 'removed-appx.json') -Encoding UTF8
    (Get-Item $aggA).LastWriteTime = (Get-Date).AddDays(-2)
    (Get-Item $aggB).LastWriteTime = (Get-Date).AddDays(-1)
    if (Test-Path $aggKey) { Remove-Item $aggKey -Recurse -Force }
    New-Item -Path $aggKey -Force | Out-Null
    New-ItemProperty -Path $aggKey -Name 'OrigVal' -Value 123 -PropertyType DWord -Force | Out-Null
    Restore-Backup -Aggregate -BackupRoot $aggRoot
    $aggProps = Get-ItemProperty -Path $aggKey
    Assert-True 'Aggregate: OrigVal lay ban ghi som nhat (42 chu khong phai 99)' ($aggProps.OrigVal -eq 42)
    Assert-True 'Aggregate: OnlyA (chi co o backup cu) duoc khoi phuc' ($aggProps.OnlyA -eq 111)
    Assert-True 'Aggregate: OnlyB (chi co o backup moi) duoc khoi phuc' ($aggProps.OnlyB -eq 222)
    $aggGen = [string](Get-Content -Path (Join-Path $aggA 'Restore-Appx.ps1') -Raw -Encoding UTF8)
    Assert-True 'Aggregate: Restore-Appx hop nhat Appx tu moi backup' (($aggGen -match 'AppA_1') -and ($aggGen -match 'AppB_2'))
}
catch {
    Write-Output ("  Aggregate loi: {0}" -f $_.Exception.Message)
    Assert-True 'Aggregate khong loi' $false
}
finally {
    if (Test-Path $aggKey) { Remove-Item $aggKey -Recurse -Force }
    if (Test-Path $aggRoot) { Remove-Item $aggRoot -Recurse -Force }
}

$invalidThrew = $false
try { Restore-Backup -BackupPath (Join-Path $env:TEMP 'Win11DebloatNoSuchBackupXYZ') } catch { $invalidThrew = $true }
Assert-True 'Restore-Backup tu choi thu muc thieu manifest.json' $invalidThrew

$taskRecNow = Get-ScheduledTaskStateRecord -TaskPath '\Microsoft\Windows\Customer Experience Improvement Program\' -TaskName 'Consolidator'
Assert-True 'Get-ScheduledTaskStateRecord doc duoc task he thong' ($taskRecNow.ContainsKey('Existed') -and $taskRecNow.ContainsKey('State'))
$guidNow = Get-ActivePowerSchemeGuid
Assert-True 'Get-ActivePowerSchemeGuid tra GUID hop le' ($guidNow -match '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
$dtNow = Get-DynamicTickState
Assert-True 'Get-DynamicTickState tra hashtable co Present/Queried' ($dtNow.ContainsKey('Present') -and $dtNow.ContainsKey('Queried'))
Assert-True 'GUI co busy-guard chong chay song song' ($scriptTextNow -match 'GuiBusy')
Assert-True 'GUI xac nhan Insane theo muc duoc tick' ($scriptTextNow -match 'hasInsaneItems')
Assert-True 'Scheduled tasks nam trong tab Gaming de bo tick duoc' ($scriptTextNow -match [regex]::Escape("Kind = 'Task'"))
Assert-True 'Co chan Appx tren host thieu Get-AppxPackage (pwsh7)' ($scriptTextNow -match [regex]::Escape('Get-Command Get-AppxPackage'))

# 15) Patched v1.0.4: pattern hep theo publisher (audit voi Appx that tren may), DNS default-route, Stop-Service khong nuot loi
$todosItem104 = $Script:AppxTweaks | Where-Object { $_.Description -match 'To Do' } | Select-Object -First 1
$walletItem104 = $Script:AppxTweaks | Where-Object { $_.Description -match 'Wallet' } | Select-Object -First 1
$oneConnectItem104 = $Script:AppxTweaks | Where-Object { $_.Description -match 'OneConnect' } | Select-Object -First 1
Assert-True 'Pattern Todos/Wallet/OneConnect da thu hep theo Microsoft.*' `
    (($todosItem104.Pattern -eq '*Microsoft.Todos*') -and ($walletItem104.Pattern -eq '*Microsoft.Wallet*') -and ($oneConnectItem104.Pattern -eq '*Microsoft.OneConnect*'))
$tikTokItem104 = $Script:AppxTweaks | Where-Object { $_.Description -match 'TikTok' } | Select-Object -First 1
$edgeItem104 = $Script:AppxTweaks | Where-Object { $_.Description -match 'Microsoft Edge \(provisioned\)' } | Select-Object -First 1
Assert-True 'Pattern TikTok/Edge da thu hep theo publisher that' `
    (($tikTokItem104.Pattern -eq '*BytedancePte.Ltd.TikTok*') -and ($edgeItem104.Pattern -eq '*Microsoft.MicrosoftEdge*'))
Assert-True 'DNS target loc theo default route IPv4 + IPv6' `
    (($scriptTextNow -match [regex]::Escape('0.0.0.0/0')) -and ($scriptTextNow -match [regex]::Escape('::/0')) -and ($scriptTextNow -match 'Get-DnsTargetAdapters'))
$dnsHelperOk = $true
try { $null = @(Get-DnsTargetAdapters) } catch { $dnsHelperOk = $false }
Assert-True 'Get-DnsTargetAdapters chay duoc tren may nay' $dnsHelperOk
Assert-True 'Stop-Service that bai duoc bao Warn chu khong nuot loi' ($scriptTextNow -match 'CHUA dung duoc')

# 16) One-liner irm | iex: file script khong duoc co BOM (BOM lam iex parse loi o param block) va thuan ASCII
$scriptBytes104 = [System.IO.File]::ReadAllBytes($scriptPath)
Assert-True 'File script khong co BOM UTF-8 (Dieu kien de irm | iex parse duoc)' `
    (-not ($scriptBytes104[0] -eq 239 -and $scriptBytes104[1] -eq 187 -and $scriptBytes104[2] -eq 191))
Assert-True 'File script thuan ASCII (chay dung o moi codepage ke ca khi khong BOM)' `
    (@($scriptBytes104 | Where-Object { $_ -gt 127 }).Count -eq 0)
$rawScriptText = [System.IO.File]::ReadAllText($scriptPath, [System.Text.Encoding]::UTF8)
$tokIex = $null; $errIex = $null
[void][System.Management.Automation.Language.Parser]::ParseInput($rawScriptText, [ref]$tokIex, [ref]$errIex)
Assert-True 'ParseInput nhu iex khong loi (one-liner chay duoc)' ($errIex.Count -eq 0)

Write-Host ''
Write-Host ("KET QUA: {0} PASS, {1} FAIL" -f $script:Pass, $script:Fail) -ForegroundColor $(if ($script:Fail -gt 0) { 'Red' } else { 'Green' })
if ($script:Fail -gt 0) {
    Write-Host 'Cac test fail:' -ForegroundColor Red
    $script:Failures | ForEach-Object { Write-Host "  - $_" }
    exit 1
}
exit 0
