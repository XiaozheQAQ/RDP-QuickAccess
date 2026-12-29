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
$testBytes = [System.IO.File]::ReadAllBytes($PSCommandPath)
Assert-True -Condition ($testBytes.Length -ge 3 -and $testBytes[0] -eq 0xEF -and $testBytes[1] -eq 0xBB -and $testBytes[2] -eq 0xBF) -Name 'Test script is UTF-8 with BOM for Windows PowerShell 5.1'

. $scriptPath

Assert-Equal -Expected '1.3.4' -Actual $script:AppVersion -Name 'App version is 1.3.4'
Assert-True -Condition ([bool](Get-Command Test-RiskyRdpFirewallRule -ErrorAction SilentlyContinue)) -Name 'Test-RiskyRdpFirewallRule is defined'
Assert-True -Condition ([bool](Get-Command Get-RiskyRdpRuleDisplayItems -ErrorAction SilentlyContinue)) -Name 'Get-RiskyRdpRuleDisplayItems is defined'
Assert-True -Condition ([bool](Get-Command Clear-StaleConsoleInput -ErrorAction SilentlyContinue)) -Name 'Clear-StaleConsoleInput is defined'
Assert-True -Condition ([bool](Get-Command Get-InteractiveInvalidMenuChoiceHandling -ErrorAction SilentlyContinue)) -Name 'Get-InteractiveInvalidMenuChoiceHandling is defined'
Assert-True -Condition ([bool](Get-Command Get-InteractiveMenuItems -ErrorAction SilentlyContinue)) -Name 'Get-InteractiveMenuItems is defined'
Assert-True -Condition ([bool](Get-Command Resolve-InteractiveMenuChoice -ErrorAction SilentlyContinue)) -Name 'Resolve-InteractiveMenuChoice is defined'
Assert-True -Condition ([bool](Get-Command Invoke-InteractiveMenu -ErrorAction SilentlyContinue)) -Name 'Invoke-InteractiveMenu is defined'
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
Assert-True -Condition ($helpOutput -match '1\.3\.4') -Name 'Help output includes version 1.3.4'
Assert-True -Condition ($helpOutput -match '0\s+退出') -Name 'Help output lists 0 as Exit'
Assert-True -Condition ($helpOutput -match 'RDP-Restore-Original\.bat') -Name 'Help output documents restore entry point'
Assert-True -Condition ($helpOutput -match 'scripts\\RDP-Enable\.bat') -Name 'Help output documents scripts folder launchers'
Assert-True -Condition ($helpOutput -match '编号交互菜单') -Name 'Help output documents the numbered interactive menu'
Assert-True -Condition ($helpOutput -match '禁止自行修改密码') -Name 'Help output documents password-change restriction'

$multiModeFailed = $false
try {
    & $hostExe -NoProfile -File $scriptPath -Enable -Status | Out-Null
    if ($LASTEXITCODE -ne 0) { $multiModeFailed = $true }
} catch {
    $multiModeFailed = $true
}
Assert-True -Condition $multiModeFailed -Name 'Multiple operation switches are rejected'

$rootBatFiles = @('RDP-QuickAccess.bat')
$scriptBatFiles = @(
    'RDP-Enable.bat',
    'RDP-Disable.bat',
    'RDP-Delete-Account.bat',
    'RDP-Disable-And-Delete.bat',
    'RDP-Status.bat',
    'RDP-Restore-Original.bat'
)
Assert-True -Condition (Test-Path -LiteralPath (Join-Path $root 'scripts')) -Name 'scripts directory is present'
foreach ($batName in $scriptBatFiles) {
    Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $root $batName))) -Name "$batName is not left in the repository root"
    Assert-True -Condition (Test-Path -LiteralPath (Join-Path (Join-Path $root 'scripts') $batName)) -Name "scripts/$batName is present"
}

$batFiles = @()
foreach ($batName in $rootBatFiles) {
    $batFiles += [pscustomobject]@{ Name = $batName; Path = (Join-Path $root $batName) }
}
foreach ($batName in $scriptBatFiles) {
    $batFiles += [pscustomobject]@{ Name = "scripts/$batName"; Path = (Join-Path (Join-Path $root 'scripts') $batName) }
}
foreach ($bat in $batFiles) {
    $text = [System.IO.File]::ReadAllText($bat.Path)
    Assert-True -Condition ($text.Contains("`r`n")) -Name "$($bat.Name) uses CRLF"
    Assert-True -Condition ($text -match '-Wait -PassThru') -Name "$($bat.Name) waits for the elevated process"
    Assert-True -Condition ($text -match 'exit 1223') -Name "$($bat.Name) reports elevation failure separately"
    Assert-True -Condition ($text -match 'RDPQA_NOPAUSE') -Name "$($bat.Name) honors RDPQA_NOPAUSE"
    Assert-True -Condition ($text -match 'exit /b %RC%') -Name "$($bat.Name) returns the elevated process exit code"
}

$source = [System.IO.File]::ReadAllText($scriptPath)
Assert-True -Condition ($source -match 'Global\\RDP-QuickAccess-Instance') -Name 'Mutating operations use a machine-wide mutex'
Assert-True -Condition ($source -match 'UserMayChangePassword \$false') -Name 'Managed account cannot change its own password'
Assert-True -Condition ($source -match 'UserMayNotChangePassword') -Name 'New-LocalUser uses the PowerShell 5.1 UserMayNotChangePassword switch'
Assert-True -Condition ($source -notmatch 'New-LocalUser[^\r\n]*UserMayChangePassword') -Name 'New-LocalUser does not use the unsupported UserMayChangePassword parameter'
Assert-True -Condition ($source -match 'Set-RdpAccountPasswordPolicy') -Name 'Enable path applies an explicit password-required policy after LocalUser cmdlets'
Assert-True -Condition ($source -match '/passwordreq:yes') -Name 'Password-required policy can be applied with net user /passwordreq:yes'
Assert-True -Condition ($source -match 'UfPasswdNotReqd') -Name 'Password-required checks inspect the SAM UF_PASSWD_NOTREQD flag'
Assert-True -Condition ($source -match 'Win32_UserAccount') -Name 'Password-required checks can fall back to Win32_UserAccount'
Assert-True -Condition ($source -match 'OrdinalIgnoreCase') -Name 'Session account matching is case-insensitive'
Assert-True -Condition ($source -match '状态文件是重解析点，拒绝读取') -Name 'State file reparse points are rejected on read'
Assert-True -Condition ($source -match 'Get-NetFirewallApplicationFilter') -Name 'Risky-rule inspection reads application filters'
Assert-True -Condition ($source -match 'Get-NetFirewallServiceFilter') -Name 'Risky-rule inspection reads service filters'
Assert-True -Condition ($source -match '\$rule \| Get-NetFirewallPortFilter' -or $source -match 'Get-AssociatedFirewallFilter') -Name 'Firewall inspection can resolve associated filters without relying only on per-rule loops'

Assert-True -Condition ([bool](Get-Command ConvertFrom-LocalAccountUserFlags -ErrorAction SilentlyContinue)) -Name 'ConvertFrom-LocalAccountUserFlags is defined'
Assert-True -Condition ([bool](Get-Command Resolve-LocalAccountPasswordPolicy -ErrorAction SilentlyContinue)) -Name 'Resolve-LocalAccountPasswordPolicy is defined'
Assert-True -Condition ([bool](Get-Command Set-RdpAccountPasswordPolicy -ErrorAction SilentlyContinue)) -Name 'Set-RdpAccountPasswordPolicy is defined'

# UF_NORMAL_ACCOUNT (0x200) with password required and user allowed to change password.
$decoded = ConvertFrom-LocalAccountUserFlags -UserFlags 0x0200
Assert-True -Condition ([bool]$decoded.PasswordRequired) -Name 'UserFlags 0x200 means a password is required'
Assert-True -Condition ([bool]$decoded.UserMayChangePassword) -Name 'UserFlags 0x200 still allows the user to change the password'
Assert-True -Condition (-not [bool]$decoded.PasswordNeverExpires) -Name 'UserFlags 0x200 does not mark the password as never-expiring'

# New-LocalUser on Windows PowerShell 5.1 leaves UF_PASSWD_NOTREQD (0x20) set.
$decoded = ConvertFrom-LocalAccountUserFlags -UserFlags 0x0220
Assert-True -Condition (-not [bool]$decoded.PasswordRequired) -Name 'UserFlags with UF_PASSWD_NOTREQD means a password is not required'
$decoded = ConvertFrom-LocalAccountUserFlags -UserFlags (0x0200 -bor 0x0040 -bor 0x10000)
Assert-True -Condition ([bool]$decoded.PasswordRequired) -Name 'Managed-account UserFlags require a password'
Assert-True -Condition (-not [bool]$decoded.UserMayChangePassword) -Name 'Managed-account UserFlags block password changes'
Assert-True -Condition ([bool]$decoded.PasswordNeverExpires) -Name 'Managed-account UserFlags mark the password as never-expiring'
Assert-True -Condition ($null -eq (ConvertFrom-LocalAccountUserFlags -UserFlags $null)) -Name 'Missing UserFlags decode to null'

# Reproduce the live 1.3.1 failure: LocalUser.PasswordRequired is False after New-LocalUser.
$policy = Resolve-LocalAccountPasswordPolicy -LocalUserPasswordRequired $false -LocalUserMayChangePassword $false -UserFlags 0x0220
Assert-True -Condition (-not [bool]$policy.PasswordRequired) -Name 'New-LocalUser leftover UF_PASSWD_NOTREQD is treated as password not required'
Assert-Equal -Expected 'UserFlags' -Actual $policy.Source -Name 'Password policy prefers UserFlags over LocalUser'

# After clearing UF_PASSWD_NOTREQD, verification must succeed even if a stale LocalUser value is False.
$policy = Resolve-LocalAccountPasswordPolicy -LocalUserPasswordRequired $false -LocalUserMayChangePassword $true -UserFlags (0x0200 -bor 0x0040 -bor 0x10000)
Assert-True -Condition ([bool]$policy.PasswordRequired) -Name 'Cleared UF_PASSWD_NOTREQD is treated as password required even if LocalUser is stale'
Assert-True -Condition (-not [bool]$policy.UserMayChangePassword) -Name 'UF_PASSWD_CANT_CHANGE wins over a stale LocalUser UserMayChangePassword value'

# PowerShell 5.1 LocalUser.PasswordRequired can be $null; that must not be coerced to False when Win32 is available.
$policy = Resolve-LocalAccountPasswordPolicy -LocalUserPasswordRequired $null -LocalUserMayChangePassword $null -Win32PasswordRequired $true -Win32PasswordChangeable $false
Assert-True -Condition ([bool]$policy.PasswordRequired) -Name 'Null LocalUser.PasswordRequired falls back to Win32_UserAccount.PasswordRequired'
Assert-True -Condition (-not [bool]$policy.UserMayChangePassword) -Name 'Null LocalUser.UserMayChangePassword falls back to Win32_UserAccount.PasswordChangeable'
Assert-Equal -Expected 'Win32_UserAccount' -Actual $policy.Source -Name 'Password policy uses Win32_UserAccount when UserFlags are unavailable'

$policy = Resolve-LocalAccountPasswordPolicy -LocalUserPasswordRequired $true -LocalUserMayChangePassword $false
Assert-True -Condition ([bool]$policy.PasswordRequired) -Name 'LocalUser.PasswordRequired is used when UserFlags and Win32 are unavailable'
Assert-True -Condition (-not [bool]$policy.UserMayChangePassword) -Name 'LocalUser.UserMayChangePassword is used when UserFlags and Win32 are unavailable'
Assert-Equal -Expected 'LocalUser' -Actual $policy.Source -Name 'Password policy falls back to LocalUser as a last resort'

$policy = Resolve-LocalAccountPasswordPolicy -LocalUserPasswordRequired $null -LocalUserMayChangePassword $null
Assert-True -Condition (-not [bool]$policy.PasswordRequired) -Name 'Unknown password-required state fails closed'
Assert-True -Condition ([bool]$policy.UserMayChangePassword) -Name 'Unknown password-change state fails closed'
Assert-Equal -Expected 'none' -Actual $policy.Source -Name 'Unknown password policy reports source none'

Assert-True -Condition ($null -eq (ConvertTo-NullableBool -Value $null)) -Name 'ConvertTo-NullableBool keeps null instead of coercing to false'
Assert-True -Condition ([bool](ConvertTo-NullableBool -Value $true)) -Name 'ConvertTo-NullableBool preserves true'
Assert-True -Condition (-not [bool](ConvertTo-NullableBool -Value $false)) -Name 'ConvertTo-NullableBool preserves false'

& $hostExe -NoProfile -File $scriptPath -Help | Out-Null
Assert-Equal -Expected 0 -Actual $LASTEXITCODE -Name 'Help exits with code 0'

$homeSupport = Test-RdpHostSupport -SystemInfo ([pscustomobject]@{
    Version = '10.0.19045'; ProductType = 'WinNT'; EditionId = 'Core'; ProductName = 'Windows 10 Home'; Caption = 'Windows 10 Home'
})
Assert-True -Condition (-not $homeSupport.Supported) -Name 'Windows Home is rejected as RDP Host'
$serverSupport = Test-RdpHostSupport -SystemInfo ([pscustomobject]@{
    Version = '10.0.20348'; ProductType = 'ServerNT'; EditionId = 'ServerStandard'; ProductName = 'Windows Server'; Caption = 'Windows Server'
})
Assert-True -Condition (-not $serverSupport.Supported) -Name 'Windows Server is rejected as RDP Host'
$oldSupport = Test-RdpHostSupport -SystemInfo ([pscustomobject]@{
    Version = '6.1.7601'; ProductType = 'WinNT'; EditionId = 'Professional'; ProductName = 'Windows 7 Professional'; Caption = 'Windows 7 Professional'
})
Assert-True -Condition (-not $oldSupport.Supported) -Name 'Windows 7 is rejected as RDP Host'
$nullSupport = Test-RdpHostSupport -SystemInfo $null
Assert-True -Condition (-not $nullSupport.Supported) -Name 'Missing OS info is rejected'

$decision = Get-RdpRegistryRestoreDecision -SnapshotExists $true -SnapshotValue 0 -CurrentExists $true -CurrentValue 0 -AppliedValue 1
Assert-Equal -Expected 'AlreadyOriginal' -Actual $decision.Action -Name 'Restore keeps value already matching snapshot'
$decision = Get-RdpRegistryRestoreDecision -SnapshotExists $true -SnapshotValue 0 -CurrentExists $true -CurrentValue 1 -AppliedValue 1
Assert-Equal -Expected 'RestoreValue' -Actual $decision.Action -Name 'Restore reverts tool-written Disable value back to original enabled state'
$decision = Get-RdpRegistryRestoreDecision -SnapshotExists $true -SnapshotValue 1 -CurrentExists $true -CurrentValue 0 -AppliedValue 0
Assert-Equal -Expected 'RestoreValue' -Actual $decision.Action -Name 'Restore reverts tool-written Enable value back to original disabled state'
$decision = Get-RdpRegistryRestoreDecision -SnapshotExists $true -SnapshotValue 0 -CurrentExists $true -CurrentValue 1 -AppliedValue 0
Assert-Equal -Expected 'Skipped' -Actual $decision.Action -Name 'Restore skips externally modified registry value'
$decision = Get-RdpRegistryRestoreDecision -SnapshotExists $false -SnapshotValue $null -CurrentExists $false -CurrentValue $null -AppliedValue 1
Assert-Equal -Expected 'AlreadyOriginal' -Actual $decision.Action -Name 'Restore treats missing original and current values as already restored'
$decision = Get-RdpRegistryRestoreDecision -SnapshotExists $false -SnapshotValue $null -CurrentExists $true -CurrentValue 1 -AppliedValue 1
Assert-Equal -Expected 'RemoveValue' -Actual $decision.Action -Name 'Restore removes a value that did not exist before the tool ran'
$decision = Get-RdpRegistryRestoreDecision -SnapshotExists $false -SnapshotValue $null -CurrentExists $true -CurrentValue 0 -AppliedValue 1
Assert-Equal -Expected 'Skipped' -Actual $decision.Action -Name 'Restore skips missing-original value after external change'

$svc = Get-TermServiceRestoreDecision -StartupTypeChanged $false -TargetStartType 'Disabled' -ServiceExists $true -CurrentStartType 'Manual'
Assert-Equal -Expected 'NoChange' -Actual $svc.Status -Name 'TermService restore is skipped when tool did not change startup type'
$svc = Get-TermServiceRestoreDecision -StartupTypeChanged $true -TargetStartType 'Disabled' -ServiceExists $true -CurrentStartType 'Manual'
Assert-Equal -Expected 'Restore' -Actual $svc.Status -Name 'TermService restore proceeds from tool-set Manual back to Disabled'
$svc = Get-TermServiceRestoreDecision -StartupTypeChanged $true -TargetStartType 'Disabled' -ServiceExists $true -CurrentStartType 'Automatic'
Assert-Equal -Expected 'Skipped' -Actual $svc.Status -Name 'TermService restore skips externally changed startup type'
$svc = Get-TermServiceRestoreDecision -StartupTypeChanged $true -TargetStartType 'Weird' -ServiceExists $true -CurrentStartType 'Manual'
Assert-Equal -Expected 'Error' -Actual $svc.Status -Name 'TermService restore rejects invalid snapshot startup type'

$next = @(Get-StatusNextActions -RdpEnabled $false -AccountExists $false -AccountManaged $false -RuleOk $false -HasSnapshot $false -Supported $true)
Assert-True -Condition (($next -join ' ') -match 'RDP-Enable\.bat') -Name 'Status recommends Enable when RDP is off'
$next = @(Get-StatusNextActions -RdpEnabled $true -AccountExists $true -AccountManaged $true -RuleOk $true -HasSnapshot $true -Supported $true)
Assert-True -Condition (($next -join ' ') -match 'RDP-Restore-Original\.bat') -Name 'Status recommends Restore when a snapshot exists'
Assert-True -Condition (($next -join ' ') -match 'RDP-Disable\.bat') -Name 'Status recommends Disable when RDP is on'

$tempRoot = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('rdpqa-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
$script:StateDirectory = $tempRoot
$script:StatePath = Join-Path -Path $tempRoot -ChildPath 'state.json'
$script:TestMachineGuid = '11111111-2222-3333-4444-555555555555'
function Get-MachineGuid { return $script:TestMachineGuid }
function Initialize-StateDirectoryAcl { param([string]$Path) }

function New-TestStateObject {
    param(
        [int]$SchemaVersion = 2,
        [string]$MachineGuid = $script:TestMachineGuid,
        [switch]$IncludeLastApplied
    )
    $rdp = [ordered]@{
        fDenyTSConnections = [pscustomobject]@{ Exists = $true; Value = 0 }
        UserAuthentication = [pscustomobject]@{ Exists = $true; Value = 1 }
        PortNumber         = [pscustomobject]@{ Exists = $true; Value = 3389 }
        SecurityLayer      = [pscustomobject]@{ Exists = $true; Value = 2 }
    }
    if ($IncludeLastApplied -or $SchemaVersion -ge 2) {
        $rdp['LastApplied'] = [pscustomobject]@{
            fDenyTSConnections = 0
            UserAuthentication = 1
        }
    }
    return [pscustomobject]@{
        SchemaVersion = $SchemaVersion
        MachineGuid   = $MachineGuid
        ComputerName  = 'TEST-PC'
        CreatedAt     = '2026-11-21 11:22:11'
        LastUpdatedAt = '2026-11-21 11:22:11'
        Rdp           = [pscustomobject]$rdp
        TermService   = [pscustomobject]@{
            StartupTypeBefore  = 'Manual'
            StartupTypeChanged = $false
            WasRunning         = $true
        }
        FirewallRuleCreated = $false
        AccountSid          = $null
    }
}

function Write-TestStateFile {
    param($State, [switch]$Bom)
    $json = $State | ConvertTo-Json -Depth 10
    $encoding = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList @([bool]$Bom)
    [System.IO.File]::WriteAllText($script:StatePath, $json, $encoding)
}

try {
    Assert-True -Condition ($null -eq (Read-StateFile)) -Name 'Missing state file returns null'

    Write-TestStateFile -State (New-TestStateObject -SchemaVersion 1) 
    $legacy = Read-StateFile
    Assert-Equal -Expected 2 -Actual ([int]$legacy.SchemaVersion) -Name 'SchemaVersion 1 is upgraded in memory to 2'
    Assert-Equal -Expected 0 -Actual ([int]$legacy.Rdp.LastApplied.fDenyTSConnections) -Name 'Legacy snapshot gets default LastApplied fDenyTSConnections=0'
    Assert-Equal -Expected 1 -Actual ([int]$legacy.Rdp.LastApplied.UserAuthentication) -Name 'Legacy snapshot gets default LastApplied UserAuthentication=1'

    Write-TestStateFile -State (New-TestStateObject -SchemaVersion 2 -IncludeLastApplied) -Bom
    $bomState = Read-StateFile
    Assert-Equal -Expected 'TEST-PC' -Actual ([string]$bomState.ComputerName) -Name 'UTF-8 BOM state files can be read'

    $v2Missing = New-TestStateObject -SchemaVersion 2
    $v2Missing.Rdp.PSObject.Properties.Remove('LastApplied')
    Write-TestStateFile -State $v2Missing
    $v2MissingFailed = $false
    try { Read-StateFile | Out-Null } catch { $v2MissingFailed = $true }
    Assert-True -Condition $v2MissingFailed -Name 'SchemaVersion 2 without LastApplied is rejected'

    Write-TestStateFile -State (New-TestStateObject -SchemaVersion 9 -IncludeLastApplied)
    $badSchemaFailed = $false
    try { Read-StateFile | Out-Null } catch { $badSchemaFailed = $true }
    Assert-True -Condition $badSchemaFailed -Name 'Unsupported schema versions are rejected'

    Write-TestStateFile -State (New-TestStateObject -SchemaVersion 2 -MachineGuid 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee' -IncludeLastApplied)
    $guidFailed = $false
    try { Read-StateFile | Out-Null } catch { $guidFailed = $true }
    Assert-True -Condition $guidFailed -Name 'State files from another machine are rejected'

    [System.IO.File]::WriteAllText($script:StatePath, '{not-json', [System.Text.Encoding]::UTF8)
    $corruptFailed = $false
    try { Read-StateFile | Out-Null } catch { $corruptFailed = $true }
    Assert-True -Condition $corruptFailed -Name 'Corrupt state JSON is rejected'

    $roundTrip = New-TestStateObject -SchemaVersion 2 -IncludeLastApplied
    Save-StateFile -State $roundTrip
    $savedRaw = [System.IO.File]::ReadAllText($script:StatePath)
    Assert-True -Condition ($savedRaw -notmatch '(?i)password') -Name 'Saved state file does not contain a password field'
    $reloaded = Read-StateFile
    Assert-Equal -Expected 2 -Actual ([int]$reloaded.SchemaVersion) -Name 'Saved state round-trips as SchemaVersion 2'
    Assert-True -Condition (-not (Test-Path -LiteralPath ($script:StatePath + '.tmp'))) -Name 'State save does not leave a temporary file'

    $script:FakeRegistry = @{}
    function Get-FakeRegistryKey {
        param([string]$Path, [string]$Name)
        return ($Path + '|' + $Name)
    }
    function Get-RegistryValueInfo {
        param([string]$Path, [string]$Name)
        $key = Get-FakeRegistryKey -Path $Path -Name $Name
        if ($script:FakeRegistry.ContainsKey($key)) {
            return [pscustomobject]@{ Exists = $true; Value = $script:FakeRegistry[$key] }
        }
        return [pscustomobject]@{ Exists = $false; Value = $null }
    }
    function Set-RdpRegistryDword {
        param([string]$Path, [string]$Name, [int]$Value)
        $script:FakeRegistry[(Get-FakeRegistryKey -Path $Path -Name $Name)] = $Value
    }
    function Remove-RdpRegistryValue {
        param([string]$Path, [string]$Name)
        $script:FakeRegistry.Remove((Get-FakeRegistryKey -Path $Path -Name $Name))
    }

    $denyKey = Get-FakeRegistryKey -Path $script:TsKey -Name 'fDenyTSConnections'
    $nlaKey = Get-FakeRegistryKey -Path $script:RdpTcpKey -Name 'UserAuthentication'

    # Scenario A: original RDP enabled, Disable wrote 1, Restore must put 0 back.
    $script:FakeRegistry[$denyKey] = 1
    $script:FakeRegistry[$nlaKey] = 1
    $restoreState = New-TestStateObject -SchemaVersion 2 -IncludeLastApplied
    $restoreState.Rdp.LastApplied.fDenyTSConnections = 1
    $restoreState.Rdp.LastApplied.UserAuthentication = 1
    $restoreResults = @(Restore-RdpRegistryState -State $restoreState)
    Assert-Equal -Expected 'Restored' -Actual $restoreResults[0].Status -Name 'Disable-then-restore puts fDenyTSConnections back to original 0'
    Assert-Equal -Expected 0 -Actual ([int]$script:FakeRegistry[$denyKey]) -Name 'Mock registry fDenyTSConnections is 0 after restore'
    Assert-Equal -Expected 'AlreadyOriginal' -Actual $restoreResults[1].Status -Name 'NLA already original remains unchanged'

    # External modification: current value is neither snapshot nor LastApplied.
    $script:FakeRegistry[$denyKey] = 1
    $script:FakeRegistry[$nlaKey] = 0
    $externalState = New-TestStateObject -SchemaVersion 2 -IncludeLastApplied
    $externalResults = @(Restore-RdpRegistryState -State $externalState)
    Assert-Equal -Expected 'Skipped' -Actual $externalResults[1].Status -Name 'Restore skips NLA after an external administrator change'
    Assert-Equal -Expected 0 -Actual ([int]$script:FakeRegistry[$nlaKey]) -Name 'Externally modified NLA value is left untouched'

    # Original value missing: restore deletes the tool-created value.
    $script:FakeRegistry.Remove($nlaKey) | Out-Null
    $script:FakeRegistry[$nlaKey] = 1
    $missingOriginal = New-TestStateObject -SchemaVersion 2 -IncludeLastApplied
    $missingOriginal.Rdp.UserAuthentication = [pscustomobject]@{ Exists = $false; Value = $null }
    $missingOriginal.Rdp.LastApplied.UserAuthentication = 1
    $missingResults = @(Restore-RdpRegistryState -State $missingOriginal)
    Assert-Equal -Expected 'Restored' -Actual $missingResults[1].Status -Name 'Restore deletes NLA value that did not exist originally'
    Assert-True -Condition (-not $script:FakeRegistry.ContainsKey($nlaKey)) -Name 'Mock registry NLA value is removed when original snapshot was missing'
} finally {
    if (Test-Path -LiteralPath $tempRoot) {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

$batTargets = @{
    'RDP-Enable.bat' = '-Enable'
    'RDP-Disable.bat' = '-DisableRdp'
    'RDP-Delete-Account.bat' = '-DeleteAccount'
    'RDP-Disable-And-Delete.bat' = '-DisableAndDelete'
    'RDP-Status.bat' = '-Status'
    'RDP-Restore-Original.bat' = '-RestoreOriginal'
}
foreach ($batName in $batTargets.Keys) {
    $batText = [System.IO.File]::ReadAllText((Join-Path (Join-Path $root 'scripts') $batName))
    Assert-True -Condition ($batText -match [regex]::Escape(('set "TARGET_ARG={0}"' -f $batTargets[$batName]))) -Name "scripts/$batName targets $($batTargets[$batName])"
    Assert-True -Condition ($batText -match '%%~fI') -Name "scripts/$batName resolves the parent directory to a full path"
    Assert-True -Condition ($batText -match [regex]::Escape('%ROOT_DIR%\RDP-QuickAccess.ps1')) -Name "scripts/$batName loads RDP-QuickAccess.ps1 from the parent directory"
    Assert-True -Condition ($batText -match 'exit /b %RC%') -Name "scripts/$batName returns the operation exit code"
}

$legacyBat = [System.IO.File]::ReadAllText((Join-Path $root 'RDP-QuickAccess.bat'))
Assert-True -Condition ($legacyBat -match 'PASS_ARGS=-Help') -Name 'Root BAT maps help switches'
Assert-True -Condition ($legacyBat -match 'PASS_ARGS=-Disable') -Name 'Root BAT maps -Disable to restore compatibility switch'
Assert-True -Condition ($legacyBat -match 'PASS_ARGS=-Menu') -Name 'Root BAT opens the interactive menu by default'
Assert-True -Condition ($legacyBat -match 'PASS_ARGS=-Enable') -Name 'Root BAT maps -Enable'
Assert-True -Condition ($legacyBat -match 'PASS_ARGS=-DisableRdp') -Name 'Root BAT maps -DisableRdp'
Assert-True -Condition ($legacyBat -match 'PASS_ARGS=-DeleteAccount') -Name 'Root BAT maps -DeleteAccount'
Assert-True -Condition ($legacyBat -match 'PASS_ARGS=-DisableAndDelete') -Name 'Root BAT maps -DisableAndDelete'
Assert-True -Condition ($legacyBat -match 'PASS_ARGS=-RestoreOriginal') -Name 'Root BAT maps -RestoreOriginal'
Assert-True -Condition ($legacyBat -match 'PASS_ARGS=-Status') -Name 'Root BAT maps -Status'
Assert-True -Condition ($legacyBat -match 'if /i "%PASS_ARGS%"=="-Help" goto :run') -Name 'Root BAT skips elevation for -Help'
Assert-True -Condition ($legacyBat -match 'exit /b 2') -Name 'Root BAT returns exit code 2 for bad arguments'
Assert-True -Condition (Test-Path -LiteralPath (Join-Path $root 'CHANGELOG.md')) -Name 'CHANGELOG.md is present'

$menuItems = @(Get-InteractiveMenuItems)
Assert-Equal -Expected 8 -Actual $menuItems.Count -Name 'Interactive menu exposes 8 numbered actions'
$expectedMenu = @{
    '1' = 'Enable'
    '2' = 'Status'
    '3' = 'DisableRdp'
    '4' = 'DeleteAccount'
    '5' = 'DisableAndDelete'
    '6' = 'RestoreOriginal'
    '7' = 'Help'
    '0' = 'Exit'
}
foreach ($number in @('1', '2', '3', '4', '5', '6', '7', '0')) {
    $resolved = Resolve-InteractiveMenuChoice -Choice $number
    Assert-True -Condition ([bool]$resolved.Valid) -Name "Menu choice $number is valid"
    Assert-Equal -Expected $expectedMenu[$number] -Actual $resolved.Action -Name "Menu choice $number maps to $($expectedMenu[$number])"
}
$exitItem = @($menuItems | Where-Object { $_.Action -eq 'Exit' })
Assert-Equal -Expected 1 -Actual $exitItem.Count -Name 'Interactive menu has a single Exit item'
Assert-Equal -Expected '0' -Actual ([string]$exitItem[0].Number) -Name 'Exit menu item uses 0'
Assert-Equal -Expected '退出' -Actual ([string]$exitItem[0].Label) -Name 'Exit menu item label is 退出'
$trimmed = Resolve-InteractiveMenuChoice -Choice '  2  '
Assert-Equal -Expected 'Status' -Actual $trimmed.Action -Name 'Menu choice trimming maps padded 2 to Status'
$trimmedExit = Resolve-InteractiveMenuChoice -Choice '  0  '
Assert-Equal -Expected 'Exit' -Actual $trimmedExit.Action -Name 'Menu choice trimming maps padded 0 to Exit'
$enableChoice = Resolve-InteractiveMenuChoice -Choice '1'
Assert-True -Condition ([bool]$enableChoice.RequiresConfirmation) -Name 'Enable menu action requires confirmation'
$statusChoice = Resolve-InteractiveMenuChoice -Choice '2'
Assert-True -Condition (-not [bool]$statusChoice.RequiresConfirmation) -Name 'Status menu action does not require confirmation'
$restoreChoice = Resolve-InteractiveMenuChoice -Choice '6'
Assert-True -Condition ([bool]$restoreChoice.RequiresConfirmation) -Name 'Restore menu action requires confirmation'
$exitChoice = Resolve-InteractiveMenuChoice -Choice '0'
Assert-True -Condition (-not [bool]$exitChoice.RequiresConfirmation) -Name 'Exit menu action does not require confirmation'
foreach ($badChoice in @('', '   ', '8', '00', '9', '01', 'enable', '1 2', 'y')) {
    $invalid = Resolve-InteractiveMenuChoice -Choice $badChoice
    Assert-True -Condition (-not [bool]$invalid.Valid) -Name "Invalid menu choice '$badChoice' is rejected"
    Assert-True -Condition (-not [string]::IsNullOrWhiteSpace([string]$invalid.Message)) -Name "Invalid menu choice '$badChoice' returns a message"
    Assert-True -Condition ([string]$invalid.Message -match '1-7') -Name "Invalid menu choice '$badChoice' mentions 1-7"
    Assert-True -Condition ([string]$invalid.Message -match '0') -Name "Invalid menu choice '$badChoice' mentions 0"
}
Assert-True -Condition (Test-AffirmativeAnswer -Answer 'y') -Name 'Confirmation accepts y'
Assert-True -Condition (Test-AffirmativeAnswer -Answer ' YES ') -Name 'Confirmation accepts YES'
Assert-True -Condition (Test-AffirmativeAnswer -Answer '是') -Name 'Confirmation accepts 是'
Assert-True -Condition (-not (Test-AffirmativeAnswer -Answer 'n')) -Name 'Confirmation rejects n'
Assert-True -Condition (-not (Test-AffirmativeAnswer -Answer '')) -Name 'Confirmation rejects empty input'

$emptyHandling = Get-InteractiveInvalidMenuChoiceHandling -Choice ''
Assert-True -Condition ([bool]$emptyHandling.Empty) -Name 'Empty menu choice is treated as empty'
Assert-True -Condition (-not [bool]$emptyHandling.ShowWarning) -Name 'Empty menu choice silently re-prompts'
Assert-True -Condition (-not [bool]$emptyHandling.Pause) -Name 'Empty menu choice does not pause for 按回车返回菜单'
Assert-True -Condition (-not [bool]$emptyHandling.RedrawMenu) -Name 'Empty menu choice does not redraw the full menu'
Assert-True -Condition ([bool]$emptyHandling.RetryPrompt) -Name 'Empty menu choice returns directly to 请选择'
$blankHandling = Get-InteractiveInvalidMenuChoiceHandling -Choice '   '
Assert-True -Condition ([bool]$blankHandling.Empty) -Name 'Whitespace-only menu choice is treated as empty'
$invalidHandling = Get-InteractiveInvalidMenuChoiceHandling -Choice '9'
Assert-True -Condition (-not [bool]$invalidHandling.Empty) -Name 'Invalid numeric menu choice is not empty'
Assert-True -Condition ([bool]$invalidHandling.ShowWarning) -Name 'Invalid menu choice shows a concise warning'
Assert-True -Condition (-not [bool]$invalidHandling.Pause) -Name 'Invalid menu choice does not pause for 按回车返回菜单'
Assert-True -Condition (-not [bool]$invalidHandling.RedrawMenu) -Name 'Invalid menu choice does not redraw the full menu'
Assert-True -Condition ([bool]$invalidHandling.RetryPrompt) -Name 'Invalid menu choice returns directly to 请选择'

$menuSource = [System.IO.File]::ReadAllText($scriptPath)
Assert-True -Condition ($menuSource -match 'Get-InteractiveInvalidMenuChoiceHandling -Choice \$rawChoice') -Name 'Interactive menu uses streamlined invalid-choice handling'
Assert-True -Condition ($menuSource -notmatch '(?s)if \(-not \[bool\]\$choice\.Valid\) \{\s*Write-Warn \(\[string\]\$choice\.Message\)\s*Wait-InteractiveMenuContinue') -Name 'Invalid menu choices no longer pause and redraw the whole menu'

$flushFailed = $false
try {
    Clear-StaleConsoleInput
} catch {
    $flushFailed = $true
}
Assert-True -Condition (-not $flushFailed) -Name 'Clear-StaleConsoleInput does not crash when stdin is redirected or non-interactive'
Assert-True -Condition ($menuSource -match 'function Clear-StaleConsoleInput') -Name 'Console input flush helper is present in the main script'
Assert-True -Condition ($menuSource -match 'Clear-StaleConsoleInput') -Name 'Interactive prompts flush stale console keystrokes'

Assert-True -Condition (Test-FirewallProgramCanMatchRdpHost -Program 'Any') -Name 'Program Any can match RDP host'
Assert-True -Condition (Test-FirewallProgramCanMatchRdpHost -Program 'System') -Name 'Program System can match RDP host'
Assert-True -Condition (Test-FirewallProgramCanMatchRdpHost -Program 'svchost.exe') -Name 'Bare svchost.exe program scope can match RDP host'
Assert-True -Condition (Test-FirewallProgramCanMatchRdpHost -Program '%SystemRoot%\system32\svchost.exe') -Name 'svchost.exe program scope can match RDP host'
Assert-True -Condition (Test-FirewallProgramCanMatchRdpHost -Program 'C:\Windows\System32\svchost.exe') -Name 'Full svchost.exe path can match RDP host'
Assert-True -Condition (-not (Test-FirewallProgramCanMatchRdpHost -Program 'C:\Users\me\AppData\Roaming\Spotify\spotify.exe')) -Name 'spotify.exe program scope cannot match RDP host'
Assert-True -Condition (-not (Test-FirewallProgramCanMatchRdpHost -Program 'C:\Program Files (x86)\Steam\steam.exe')) -Name 'Steam program scope cannot match RDP host'
Assert-True -Condition (Test-FirewallServiceCanMatchRdpHost -Service 'Any') -Name 'Service Any can match TermService'
Assert-True -Condition (Test-FirewallServiceCanMatchRdpHost -Service 'TermService') -Name 'TermService scope can match RDP host'
Assert-True -Condition (-not (Test-FirewallServiceCanMatchRdpHost -Service 'Dnscache')) -Name 'Unrelated service scope cannot match TermService'
Assert-True -Condition (Test-FirewallPackageCanMatchRdpHost -Package 'Any') -Name 'Package Any can match RDP host'
Assert-True -Condition (-not (Test-FirewallPackageCanMatchRdpHost -Package 'Microsoft.WindowsAlarms_8wekyb3d8bbwe')) -Name 'Unrelated UWP package scope cannot match RDP host'

Assert-True -Condition (Test-RiskyRdpFirewallRule -Protocol 'TCP' -LocalPort 'Any' -RemoteAddress 'Any' -Program 'Any' -Service 'Any' -Package 'Any') -Name 'Unscoped Any/Any inbound rule is flagged as risky'
Assert-True -Condition (Test-RiskyRdpFirewallRule -Protocol 'TCP' -LocalPort '3389' -RemoteAddress 'Any' -Program 'Any' -Service 'TermService' -Package 'Any') -Name 'Unscoped TermService TCP 3389 Any-remote rule is flagged'
Assert-True -Condition (Test-RiskyRdpFirewallRule -Protocol 'TCP' -LocalPort '3389' -RemoteAddress 'Any' -Program '%SystemRoot%\system32\svchost.exe' -Service 'TermService' -Package 'Any') -Name 'svchost.exe TermService TCP 3389 Any-remote rule is flagged'
Assert-True -Condition (Test-RiskyRdpFirewallRule -Protocol 'Any' -LocalPort '3380-3390' -RemoteAddress 'Any' -Program 'System' -Service 'Any' -Package 'Any') -Name 'System-scoped port range covering 3389 with Any remote is flagged'
Assert-True -Condition (-not (Test-RiskyRdpFirewallRule -Protocol 'TCP' -LocalPort 'Any' -RemoteAddress 'Any' -Program 'C:\Program Files\Spotify\spotify.exe' -Service 'Any' -Package 'Any')) -Name 'spotify.exe LocalPort=Any rule is not treated as RDP exposure'
Assert-True -Condition (-not (Test-RiskyRdpFirewallRule -Protocol 'TCP' -LocalPort 'Any' -RemoteAddress 'Any' -Program 'C:\Program Files (x86)\Steam\steam.exe' -Service 'Any' -Package 'Any')) -Name 'Steam LocalPort=Any rule is not treated as RDP exposure'
Assert-True -Condition (-not (Test-RiskyRdpFirewallRule -Protocol 'TCP' -LocalPort 'Any' -RemoteAddress 'Any' -Program 'Any' -Service 'Any' -Package 'Microsoft.WindowsCalculator_8wekyb3d8bbwe')) -Name 'UWP package LocalPort=Any rule is not treated as RDP exposure'
Assert-True -Condition (-not (Test-RiskyRdpFirewallRule -Protocol 'TCP' -LocalPort '3389' -RemoteAddress 'LocalSubnet' -Program 'Any' -Service 'TermService' -Package 'Any')) -Name 'LocalSubnet-scoped 3389 rule is not flagged as Any-remote risk'
Assert-True -Condition (-not (Test-RiskyRdpFirewallRule -Protocol 'UDP' -LocalPort '3389' -RemoteAddress 'Any' -Program 'Any' -Service 'TermService' -Package 'Any')) -Name 'UDP 3389 rule is not flagged as TCP RDP exposure'
Assert-True -Condition (-not (Test-RiskyRdpFirewallRule -Protocol 'TCP' -LocalPort '3390' -RemoteAddress 'Any' -Program 'Any' -Service 'Any' -Package 'Any')) -Name 'Rule for a different local port is not flagged'

Assert-Equal -Expected 'LocalPort 与 RemoteAddress 均为 Any' -Actual (Get-RiskyRdpRuleReason -LocalPort 'Any' -RemoteAddress 'Any' -Protocol 'TCP') -Name 'Any/Any risky rule reason stays explicit'
Assert-Equal -Expected 'LocalPort=3389，RemoteAddress 为 Any' -Actual (Get-RiskyRdpRuleReason -LocalPort '3389' -RemoteAddress 'Any' -Protocol 'TCP') -Name 'Explicit LocalPort=3389 risky rule reason is distinct from Any'
Assert-Equal -Expected 'LocalPort 包含 3389，RemoteAddress 为 Any' -Actual (Get-RiskyRdpRuleReason -LocalPort '3380-3390' -RemoteAddress 'Any' -Protocol 'TCP') -Name 'Port range covering 3389 uses a distinct risky-rule reason'
Assert-True -Condition ($null -eq (Get-RiskyRdpRuleReason -LocalPort '3390' -RemoteAddress 'Any' -Protocol 'TCP')) -Name 'Non-3389 ports do not produce a risky-rule reason'

$manyRules = @()
for ($i = 1; $i -le 20; $i++) {
    $manyRules += [pscustomobject]@{ DisplayName = "Rule$i"; Profile = 'Any'; RemoteAddress = 'Any'; Reason = 'LocalPort 与 RemoteAddress 均为 Any' }
}
$truncated = Get-RiskyRdpRuleDisplayItems -Rules $manyRules -Limit 12
Assert-Equal -Expected 20 -Actual ([int]$truncated.TotalCount) -Name 'Risky-rule display keeps the full match count'
Assert-Equal -Expected 12 -Actual @($truncated.Shown).Count -Name 'Risky-rule display shows at most 12 detailed rules'
Assert-Equal -Expected 8 -Actual ([int]$truncated.OmittedCount) -Name 'Risky-rule display reports omitted remainder'
$shortDisplay = Get-RiskyRdpRuleDisplayItems -Rules @($manyRules[0..2]) -Limit 12
Assert-Equal -Expected 3 -Actual @($shortDisplay.Shown).Count -Name 'Short risky-rule lists are not truncated'
Assert-Equal -Expected 0 -Actual ([int]$shortDisplay.OmittedCount) -Name 'Short risky-rule lists omit nothing'
Assert-True -Condition ($menuSource -match 'Get-NetFirewallPortFilter') -Name 'Firewall inspection still reads port filters'
Assert-True -Condition ($menuSource -match 'ConvertTo-FirewallFilterMap') -Name 'Firewall inspection builds bulk filter maps'
Assert-True -Condition ($menuSource -match 'InstanceID') -Name 'Firewall inspection looks up filters by InstanceID'
Assert-True -Condition ($menuSource -match '正在检查可能扩大 TCP 3389 暴露范围的入站防火墙规则') -Name 'Firewall inspection prints a progress line'
Assert-True -Condition ($menuSource -match '其余 \{0\} 条省略') -Name 'Firewall inspection truncates long risky-rule lists'

$defaultOutFile = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('rdpqa-menu-' + [guid]::NewGuid().ToString('N') + '.txt')
$defaultErrFile = $defaultOutFile + '.err'
$defaultInFile = $defaultOutFile + '.in'
[System.IO.File]::WriteAllText($defaultInFile, '')
$defaultProc = Start-Process -FilePath $hostExe -ArgumentList @('-NoProfile', '-File', $scriptPath) -Wait -PassThru -NoNewWindow -RedirectStandardInput $defaultInFile -RedirectStandardOutput $defaultOutFile -RedirectStandardError $defaultErrFile
$defaultMenuOutput = ''
if (Test-Path -LiteralPath $defaultOutFile) { $defaultMenuOutput += [System.IO.File]::ReadAllText($defaultOutFile) }
if (Test-Path -LiteralPath $defaultErrFile) { $defaultMenuOutput += [System.IO.File]::ReadAllText($defaultErrFile) }
Remove-Item -LiteralPath $defaultOutFile, $defaultErrFile, $defaultInFile -Force -ErrorAction SilentlyContinue
Assert-True -Condition ($defaultProc.ExitCode -ne 0) -Name 'Default invocation does not silently enable RDP'
Assert-True -Condition ($defaultMenuOutput -match '交互菜单需要可输入的控制台|需要管理员权限|无法读取菜单输入') -Name 'Default invocation reports that the interactive menu cannot start unattended'

function Test-CurrentProcessElevated {
    if ($env:OS -ne 'Windows_NT') { return $false }
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $identity
        return [bool]$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

$testSource = [System.IO.File]::ReadAllText($PSCommandPath)
Assert-True -Condition ($testSource -match 'Test-CurrentProcessElevated') -Name 'Windows BAT runtime tests check whether the test runner is elevated'
Assert-True -Condition ($testSource -match 'skip default RDP-QuickAccess.bat menu launch') -Name 'Non-elevated Windows test runs skip the default BAT menu launch that would trigger UAC'

if ($env:OS -eq 'Windows_NT') {
    $env:RDPQA_NOPAUSE = '1'
    $helpBat = Join-Path $root 'RDP-QuickAccess.bat'
    $helpProc = Start-Process -FilePath $env:ComSpec -ArgumentList @('/c', ('"{0}" -Help' -f $helpBat)) -Wait -PassThru -NoNewWindow
    Assert-Equal -Expected 0 -Actual $helpProc.ExitCode -Name 'RDP-QuickAccess.bat -Help exits 0 without elevation'
    $badProc = Start-Process -FilePath $env:ComSpec -ArgumentList @('/c', ('"{0}" -Nope' -f $helpBat)) -Wait -PassThru -NoNewWindow
    Assert-Equal -Expected 2 -Actual $badProc.ExitCode -Name 'RDP-QuickAccess.bat rejects unsupported arguments with exit 2'
    $tooManyProc = Start-Process -FilePath $env:ComSpec -ArgumentList @('/c', ('"{0}" -Status -Help' -f $helpBat)) -Wait -PassThru -NoNewWindow
    Assert-Equal -Expected 2 -Actual $tooManyProc.ExitCode -Name 'RDP-QuickAccess.bat rejects too many arguments with exit 2'

    $isElevated = Test-CurrentProcessElevated
    if ($isElevated) {
        $menuOutFile = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('rdpqa-bat-menu-' + [guid]::NewGuid().ToString('N') + '.txt')
        $menuErrFile = $menuOutFile + '.err'
        $menuInFile = $menuOutFile + '.in'
        [System.IO.File]::WriteAllText($menuInFile, '')
        $menuProc = Start-Process -FilePath $env:ComSpec -ArgumentList @('/c', ('"{0}"' -f $helpBat)) -Wait -PassThru -NoNewWindow -RedirectStandardInput $menuInFile -RedirectStandardOutput $menuOutFile -RedirectStandardError $menuErrFile
        Remove-Item -LiteralPath $menuOutFile, $menuErrFile, $menuInFile -Force -ErrorAction SilentlyContinue
        Assert-True -Condition ($menuProc.ExitCode -ne 0) -Name 'Unelevated or unattended RDP-QuickAccess.bat default menu does not succeed silently'
    } else {
        # Default RDP-QuickAccess.bat requests UAC via Start-Process -Verb RunAs -Wait.
        # Launching it from a non-elevated desktop would block this suite on the consent dialog.
        Assert-True -Condition ($legacyBat -match 'Verb RunAs') -Name 'Default RDP-QuickAccess.bat still requests elevation when the caller is not admin'
        Assert-True -Condition (-not $isElevated) -Name 'Non-elevated Windows test runner will skip default RDP-QuickAccess.bat menu launch to avoid UAC'
        Write-Host '[SKIP] Non-elevated session: skip default RDP-QuickAccess.bat menu launch to avoid an interactive UAC prompt' -ForegroundColor Yellow
    }
}

Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $passed, $failed) -ForegroundColor Cyan
if ($failed -gt 0) {
    exit 1
}
exit 0
