[CmdletBinding()]
param(
    [switch]$Fix,
    [switch]$Restore
)

$ErrorActionPreference = 'Stop'
$backupDir = Join-Path $env:TEMP 'printer-fix-backup'
$backupFile = Join-Path $backupDir 'printer-backup.json'
$printKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Print'
$rpcPolicyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Printers\RPC'
$defaultPrinterKey = 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Windows'

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = New-Object Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-RegValue {
    param([string]$Path, [string]$Name)
    try {
        $item = Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop
        return $item.$Name
    } catch {
        return $null
    }
}

function Restart-Spooler {
    try {
        Restart-Service -Name Spooler -Force -ErrorAction Stop
        Write-Host '已经重启 Print Spooler 服务。'
    } catch {
        Write-Host ('重启 Print Spooler 失败：' + $_.Exception.Message)
        Write-Host '可以手动打开 services.msc，找到 Print Spooler 右键重新启动。'
    }
}

function Show-ErrorHelp {
    Write-Host ''
    Write-Host '常见报错和处理办法：'
    Write-Host '  0x0000011b  连共享打印机时报。先在共享打印机的那台电脑上更新系统，'
    Write-Host '              不行再在主机上运行本脚本的 -Fix，或者打印机有网口就直接按 IP 添加。'
    Write-Host '  0x00000709  设置默认打印机或连共享打印机时报。先关掉“让 Windows 管理默认打印机”，'
    Write-Host '              还不行在主机上运行 -Fix。'
    Write-Host '  0x00000bc4  Win11 22H2 添加网络打印机时报。22H2 默认用 RPC over TCP，'
    Write-Host '              检查主机防火墙有没有放行 135 端口和 49152-65535 端口，或者用 -Fix。'
    Write-Host ''
}

if ($Restore) {
    if (-not (Test-Admin)) {
        Write-Host '还原注册表需要管理员权限，请右键开始菜单打开“终端(管理员)”再运行。'
        exit 2
    }
    if (-not (Test-Path -LiteralPath $backupFile)) {
        Write-Host ('没找到备份文件：' + $backupFile)
        Write-Host '说明这台电脑还没运行过 -Fix，不需要还原。'
        exit 0
    }
    $state = Get-Content -LiteralPath $backupFile -Raw -Encoding UTF8 | ConvertFrom-Json

    if ($state.PrintValueExisted) {
        New-ItemProperty -Path $printKey -Name 'RpcAuthnLevelPrivacyEnabled' -PropertyType DWord -Value ([int]$state.PrintValue) -Force | Out-Null
        Write-Host ('RpcAuthnLevelPrivacyEnabled 已还原成 ' + $state.PrintValue)
    } else {
        if ($null -ne (Get-RegValue -Path $printKey -Name 'RpcAuthnLevelPrivacyEnabled')) {
            Remove-ItemProperty -Path $printKey -Name 'RpcAuthnLevelPrivacyEnabled' -ErrorAction SilentlyContinue
            Write-Host 'RpcAuthnLevelPrivacyEnabled 原来没有，已经删掉。'
        }
    }

    if ($state.RpcPolicyValueExisted) {
        New-Item -Path $rpcPolicyKey -Force | Out-Null
        New-ItemProperty -Path $rpcPolicyKey -Name 'RpcUseNamedPipeProtocol' -PropertyType DWord -Value ([int]$state.RpcPolicyValue) -Force | Out-Null
        Write-Host ('RpcUseNamedPipeProtocol 已还原成 ' + $state.RpcPolicyValue)
    } else {
        if ($null -ne (Get-RegValue -Path $rpcPolicyKey -Name 'RpcUseNamedPipeProtocol')) {
            Remove-ItemProperty -Path $rpcPolicyKey -Name 'RpcUseNamedPipeProtocol' -ErrorAction SilentlyContinue
            Write-Host 'RpcUseNamedPipeProtocol 原来没有，已经删掉。'
        }
    }

    Restart-Spooler
    Write-Host ''
    Write-Host '还原完了。如果打印机还是连不上，把两台电脑都更新到最新再试。'
    exit 0
}

if ($Fix) {
    if (-not (Test-Admin)) {
        Write-Host '修改注册表需要管理员权限，请右键开始菜单打开“终端(管理员)”再运行。'
        exit 2
    }
    $build = [Environment]::OSVersion.Version.Build
    Write-Host '开始修复，先备份当前的值...'
    if (-not (Test-Path -LiteralPath $backupDir)) {
        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    }
    if (-not (Test-Path -LiteralPath $backupFile)) {
        $oldPrint = Get-RegValue -Path $printKey -Name 'RpcAuthnLevelPrivacyEnabled'
        $oldPolicy = Get-RegValue -Path $rpcPolicyKey -Name 'RpcUseNamedPipeProtocol'
        $state = [ordered]@{
            SavedAt               = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
            PrintValueExisted     = ($null -ne $oldPrint)
            PrintValue            = $oldPrint
            RpcPolicyValueExisted = ($null -ne $oldPolicy)
            RpcPolicyValue        = $oldPolicy
        }
        $state | ConvertTo-Json | Set-Content -LiteralPath $backupFile -Encoding UTF8
        Write-Host ('原来的值已备份到 ' + $backupFile)
    } else {
        Write-Host '之前已经备份过，这次不覆盖备份文件。'
    }

    New-ItemProperty -Path $printKey -Name 'RpcAuthnLevelPrivacyEnabled' -PropertyType DWord -Value 0 -Force | Out-Null
    Write-Host 'RpcAuthnLevelPrivacyEnabled 已设为 0。'

    if ($build -ge 22621) {
        New-Item -Path $rpcPolicyKey -Force | Out-Null
        New-ItemProperty -Path $rpcPolicyKey -Name 'RpcUseNamedPipeProtocol' -PropertyType DWord -Value 1 -Force | Out-Null
        Write-Host '检测到 Win11 22H2 及以上，RpcUseNamedPipeProtocol 已设为 1。'
    }

    Restart-Spooler
    Write-Host ''
    Write-Host '改完了。去连打印机的那台电脑上重新添加一次共享打印机试试。'
    Write-Host '提醒一下：这样等于关掉了 CVE-2021-1678 的防护，只在信得过的局域网里用，'
    Write-Host '弄好以后最好运行 -Restore 改回去，或者把两台电脑都更新到最新。'
    Write-Host '想改回去就运行：powershell -ExecutionPolicy Bypass -File .\fix-printer.ps1 -Restore'
    exit 0
}

Write-Host ''
Write-Host '共享打印机检查（只看不改）' -ForegroundColor Cyan
$os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
if ($null -ne $os) {
    Write-Host ('系统：' + $os.Caption + '，版本 ' + $os.Version)
}
Write-Host ('当前 build：' + [Environment]::OSVersion.Version.Build)

$spooler = Get-Service -Name Spooler -ErrorAction SilentlyContinue
if ($null -eq $spooler) {
    Write-Host 'Print Spooler 服务：没找到'
} else {
    Write-Host ('Print Spooler 服务：' + $spooler.Status + '，启动类型 ' + $spooler.StartType)
}

try {
    $shared = @(Get-Printer -ErrorAction Stop | Where-Object { $_.Shared -eq $true })
    if ($shared.Count -eq 0) {
        Write-Host '本机共享出去的打印机：没有'
    } else {
        Write-Host '本机共享出去的打印机：'
        foreach ($p in $shared) {
            Write-Host ('  ' + $p.Name + ' 共享名 ' + $p.ShareName)
        }
    }
} catch {
    Write-Host '读取共享打印机列表失败，可以手动打开“打印机和扫描仪”看。'
}

$privacy = Get-RegValue -Path $printKey -Name 'RpcAuthnLevelPrivacyEnabled'
if ($null -eq $privacy) {
    Write-Host 'RpcAuthnLevelPrivacyEnabled：没有这个值（系统默认按 1 处理）'
} else {
    Write-Host ('RpcAuthnLevelPrivacyEnabled：' + $privacy + '（0 表示已关掉加强验证）')
}
$namedPipe = Get-RegValue -Path $rpcPolicyKey -Name 'RpcUseNamedPipeProtocol'
if ($null -eq $namedPipe) {
    Write-Host 'RpcUseNamedPipeProtocol：没有设置'
} else {
    Write-Host ('RpcUseNamedPipeProtocol：' + $namedPipe)
}

# 0x00000709 很多时候跟这个开关有关，顺手看一下（这里只看不改）
$legacyDefault = Get-RegValue -Path $defaultPrinterKey -Name 'LegacyDefaultPrinterMode'
if ($null -eq $legacyDefault) {
    Write-Host 'LegacyDefaultPrinterMode：没有这个值（Windows 在自动管理默认打印机，报 0x00000709 可以先关掉它）'
} elseif ([int]$legacyDefault -eq 1) {
    Write-Host 'LegacyDefaultPrinterMode：1（已经关掉了“让 Windows 管理默认打印机”）'
} else {
    Write-Host ('LegacyDefaultPrinterMode：' + $legacyDefault + '（Windows 还在自动管理默认打印机）')
}

Write-Host ''
Write-Host '最近装的几条更新：'
try {
    $hotfixes = @(Get-CimInstance -ClassName Win32_QuickFixEngineering -ErrorAction Stop | Where-Object { $_.HotFixID } | Sort-Object -Property InstalledOn -Descending | Select-Object -First 3)
    foreach ($h in $hotfixes) {
        $when = '未知'
        if ($h.InstalledOn) { $when = ([datetime]$h.InstalledOn).ToString('yyyy-MM-dd') }
        Write-Host ('  ' + $h.HotFixID + '  ' + $when)
    }
} catch {
    Write-Host '  读取更新记录失败。'
}

Show-ErrorHelp
Write-Host '如果确认要在本机（共享打印机的那台）上关闭加强验证，用管理员身份运行：'
Write-Host '  powershell -ExecutionPolicy Bypass -File .\fix-printer.ps1 -Fix'
Write-Host '改完想还原：'
Write-Host '  powershell -ExecutionPolicy Bypass -File .\fix-printer.ps1 -Restore'
