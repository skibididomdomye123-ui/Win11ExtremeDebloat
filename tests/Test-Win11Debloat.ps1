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
    $codeText = [string](Get-Content -Path $scriptPath -Raw -Encoding UTF8)
    $sb = [scriptblock]::Create($codeText)
    & $sb -NoGui -DryRun -Preset Safe -ForceInsane *>$null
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

Write-Host ''
Write-Host ("KET QUA: {0} PASS, {1} FAIL" -f $script:Pass, $script:Fail) -ForegroundColor $(if ($script:Fail -gt 0) { 'Red' } else { 'Green' })
if ($script:Fail -gt 0) {
    Write-Host 'Cac test fail:' -ForegroundColor Red
    $script:Failures | ForEach-Object { Write-Host "  - $_" }
    exit 1
}
exit 0
