#requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$scriptPath = Join-Path $root 'RDP-QuickAccess.ps1'
$failed = 0
$passed = 0

function Assert-True {
    param(
        [Parameter(Mandatory = $true)][bool]$Condition,
        [Parameter(Mandatory = $true)][string]$Name
    )
    if ($Condition) {
        Write-Host "[PASS] $Name" -ForegroundColor Green
        $script:passed++
    } else {
        Write-Host "[FAIL] $Name" -ForegroundColor Red
        $script:failed++
    }
}

function Assert-Equal {
    param(
        $Expected,
        $Actual,
        [Parameter(Mandatory = $true)][string]$Name
    )
    Assert-True -Condition ($Expected -eq $Actual) -Name "$Name (expected=$Expected actual=$Actual)"
}

Write-Host 'RDP-QuickAccess validation' -ForegroundColor Cyan

$parseErrors = $null
$tokens = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
Assert-Equal -Expected 0 -Actual @($parseErrors).Count -Name 'PowerShell AST parse has no errors'
$functions = @($ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true))
Assert-True -Condition ($functions.Count -ge 70) -Name "Script defines core functions ($($functions.Count))"

$bytes = [System.IO.File]::ReadAllBytes($scriptPath)
Assert-True -Condition ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) -Name 'PS1 is UTF-8 with BOM for Windows PowerShell 5.1'

. $scriptPath

Assert-Equal -Expected '1.3' -Actual $script:AppVersion -Name 'App version is 1.3'
Assert-True -Condition ([bool](Get-Command Enter-OperationLock -ErrorAction SilentlyContinue)) -Name 'Enter-OperationLock is defined'
Assert-True -Condition ([bool](Get-Command Exit-OperationLock -ErrorAction SilentlyContinue)) -Name 'Exit-OperationLock is defined'

Enter-OperationLock
$mutexJob = Start-Job -ScriptBlock {
    . $using:scriptPath
    try {
        Enter-OperationLock
        Exit-OperationLock
        return 'acquired'
    } catch {
        return $_.Exception.Message
    }
}
$mutexJobResult = Receive-Job -Job $mutexJob -Wait -AutoRemoveJob
Exit-OperationLock
Assert-True -Condition ($mutexJobResult -match '已有另一个 RDP-QuickAccess 操作正在运行') -Name 'Second mutating instance is rejected while lock is held'

Assert-True -Condition (Test-PrivateIPv4 -Address '10.0.0.8') -Name 'RFC1918 10/8 is private'
Assert-True -Condition (Test-PrivateIPv4 -Address '172.16.1.1') -Name 'RFC1918 172.16/12 start is private'
Assert-True -Condition (Test-PrivateIPv4 -Address '172.31.255.254') -Name 'RFC1918 172.16/12 end is private'
Assert-True -Condition (Test-PrivateIPv4 -Address '192.168.1.20') -Name 'RFC1918 192.168/16 is private'
Assert-True -Condition (-not (Test-PrivateIPv4 -Address '172.15.0.1')) -Name '172.15 is not private'
Assert-True -Condition (-not (Test-PrivateIPv4 -Address '8.8.8.8')) -Name 'Public IPv4 is not private'
Assert-True -Condition (-not (Test-PrivateIPv4 -Address '127.0.0.1')) -Name 'Loopback is not treated as LAN address'
Assert-True -Condition (-not (Test-PrivateIPv4 -Address '192.168.1')) -Name 'Incomplete IPv4 is rejected'
Assert-True -Condition (-not (Test-PrivateIPv4 -Address '192.168.1.256')) -Name 'Out-of-range octet is rejected'

Assert-True -Condition (Test-FirewallPortIncludes -Ports @('3389') -Port 3389) -Name 'Exact port 3389 matches'
Assert-True -Condition (Test-FirewallPortIncludes -Ports @('3380-3390') -Port 3389) -Name 'Port range including 3389 matches'
Assert-True -Condition (Test-FirewallPortIncludes -Ports @('Any') -Port 3389) -Name 'LocalPort Any includes 3389'
Assert-True -Condition (-not (Test-FirewallPortIncludes -Ports @('3390') -Port 3389)) -Name 'Different port does not match'
Assert-True -Condition (-not (Test-FirewallPortIncludes -Ports @('3390-3400') -Port 3389)) -Name 'Range excluding 3389 does not match'

Assert-Equal -Expected '专用（Private）' -Actual (Format-NetworkCategory -Category 'Private') -Name 'Private category label'
Assert-Equal -Expected '公用（Public）' -Actual (Format-NetworkCategory -Category 'Public') -Name 'Public category label'
Assert-Equal -Expected '域（Domain）' -Actual (Format-NetworkCategory -Category 'DomainAuthenticated') -Name 'Domain category label'
Assert-Equal -Expected 'Automatic' -Actual (ConvertTo-ServiceStartupType -StartMode 'Auto') -Name 'Auto maps to Automatic'
Assert-Equal -Expected 'Manual' -Actual (ConvertTo-ServiceStartupType -StartMode 'Manual') -Name 'Manual startup type'
Assert-Equal -Expected 'Public' -Actual (Get-FirewallProfileNameForCategory -Category 'Public') -Name 'Public maps to firewall profile'

$passwords = @()
for ($i = 0; $i -lt 20; $i++) {
    $passwords += New-SecurePassword -Length 24
}
$unique = @($passwords | Select-Object -Unique)
Assert-Equal -Expected 20 -Actual $unique.Count -Name 'Generated passwords are unique across samples'
$allowed = 'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789!#%&*+-=?@^_~'
$passwordShapeOk = $true
foreach ($password in $passwords) {
    if ($password.Length -ne 24) { $passwordShapeOk = $false }
    if ($password -cnotmatch '[a-z]') { $passwordShapeOk = $false }
    if ($password -cnotmatch '[A-Z]') { $passwordShapeOk = $false }
    if ($password -cnotmatch '[2-9]') { $passwordShapeOk = $false }
    if ($password -notmatch '[!#%&*+\-=?@^_~]') { $passwordShapeOk = $false }
    if ($password -cmatch '[lIO01]') { $passwordShapeOk = $false }
    foreach ($ch in $password.ToCharArray()) {
        if ($allowed.IndexOf($ch) -lt 0) { $passwordShapeOk = $false }
    }
}
Assert-True -Condition $passwordShapeOk -Name 'Generated passwords meet length, class, and charset rules'

$tooShort = $false
try {
    New-SecurePassword -Length 16 | Out-Null
} catch {
    $tooShort = $true
}
Assert-True -Condition $tooShort -Name 'Passwords shorter than 24 are rejected'

$hostExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$helpOutput = & $hostExe -NoProfile -File $scriptPath -Help 2>&1 | Out-String
Assert-True -Condition ($helpOutput -match '1\.3') -Name 'Help output includes version 1.3'
Assert-True -Condition ($helpOutput -match 'RDP-Restore-Original\.bat') -Name 'Help output documents restore entry point'
Assert-True -Condition ($helpOutput -match '禁止自行修改密码') -Name 'Help output documents password-change restriction'

$multiModeFailed = $false
try {
    & $hostExe -NoProfile -File $scriptPath -Enable -Status | Out-Null
    if ($LASTEXITCODE -ne 0) { $multiModeFailed = $true }
} catch {
    $multiModeFailed = $true
}
Assert-True -Condition $multiModeFailed -Name 'Multiple operation switches are rejected'

$batFiles = @(
    'RDP-QuickAccess.bat',
    'RDP-Enable.bat',
    'RDP-Disable.bat',
    'RDP-Delete-Account.bat',
    'RDP-Disable-And-Delete.bat',
    'RDP-Status.bat',
    'RDP-Restore-Original.bat'
)
foreach ($batName in $batFiles) {
    $batPath = Join-Path $root $batName
    $text = [System.IO.File]::ReadAllText($batPath)
    Assert-True -Condition ($text.Contains("`r`n")) -Name "$batName uses CRLF"
    Assert-True -Condition ($text -match '-Wait -PassThru') -Name "$batName waits for the elevated process"
    Assert-True -Condition ($text -match 'exit 1223') -Name "$batName reports elevation failure separately"
    Assert-True -Condition ($text -match 'RDPQA_NOPAUSE') -Name "$batName honors RDPQA_NOPAUSE"
}

$source = [System.IO.File]::ReadAllText($scriptPath)
Assert-True -Condition ($source -match 'Global\\RDP-QuickAccess-Instance') -Name 'Mutating operations use a machine-wide mutex'
Assert-True -Condition ($source -match 'UserMayChangePassword \$false') -Name 'Managed account cannot change its own password'
Assert-True -Condition ($source -match 'OrdinalIgnoreCase') -Name 'Session account matching is case-insensitive'
Assert-True -Condition ($source -match '状态文件是重解析点，拒绝读取') -Name 'State file reparse points are rejected on read'

Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $passed, $failed) -ForegroundColor Cyan
if ($failed -gt 0) {
    exit 1
}
exit 0
