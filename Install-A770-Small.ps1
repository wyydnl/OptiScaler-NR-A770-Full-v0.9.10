[CmdletBinding()]
param(
    [string]$GameDir,
    [ValidateSet('auto','dxgi.dll','winmm.dll','d3d12.dll','version.dll','winhttp.dll','dbghelp.dll','wininet.dll')]
    [string]$ProxyDll = 'auto',
    [ValidateSet('Enhanced','Builtin')]
    [string]$AttachMode = 'Enhanced',
    [ValidateSet(0,360,480,540,720)]
    [int]$InputHeight = 540,
    [switch]$Uninstall,
    [switch]$SkipPreflight,
    [switch]$CollectLogs,
    [switch]$ForceRegistrySpoof,
    [ValidateSet('Home','Insert')]
    [string]$MenuKey = 'Home'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module "$PSHOME/Modules/Microsoft.PowerShell.Utility" -Force
if ($env:A770_GUI_UTF8 -eq '1') {
    try {
        $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
        [Console]::OutputEncoding = $utf8NoBom
        $OutputEncoding = $utf8NoBom
    } catch {}
}

$PackageDir = $PSScriptRoot
$LogRoot = Join-Path $PackageDir 'logs'
New-Item -ItemType Directory -Force -Path $LogRoot | Out-Null
$LogPath = Join-Path $LogRoot ('setup-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '.log')
Start-Transcript -Path $LogPath | Out-Null
Write-Host 'OptiScaler-NR Intel Arc A770 v0.9.10 (Full 71块 + Small 31块) | 该项目由安曦和布丁制作完成 | 感谢@灰葉白鸠 与 @安曦 与@CC 提供资料' -ForegroundColor Cyan

trap {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    if ($_.ScriptStackTrace) { Write-Host $_.ScriptStackTrace }
    Write-Host "Log: $LogPath"
    try { Stop-Transcript | Out-Null } catch {}
    exit 1
}

if (-not $GameDir) {
    Add-Type -AssemblyName System.Windows.Forms
    $picker = New-Object System.Windows.Forms.OpenFileDialog
    $picker.Title = '选择游戏的实际 DX12 渲染程序 EXE（不要选择启动器）'
    $picker.Filter = '游戏程序 (*.exe)|*.exe'
    if ($picker.ShowDialog() -ne [Windows.Forms.DialogResult]::OK) {
        Stop-Transcript | Out-Null
        exit 0
    }
    $GameDir = $picker.FileName
    $picker.Dispose()
}

$GameDir = [IO.Path]::GetFullPath($GameDir.Trim('"'))
$exe = $null
if (Test-Path -LiteralPath $GameDir -PathType Leaf) {
    if ([IO.Path]::GetExtension($GameDir) -ine '.exe') {
        throw '请选择实际游戏可执行文件 (.exe)。'
    }
    $exe = [IO.Path]::GetFileNameWithoutExtension($GameDir)
    $GameDir = Split-Path -Parent $GameDir
}
if (-not $exe) {
    if (Test-Path "$GameDir/bin/x64_dx12/witcher3.exe") { $GameDir = Join-Path $GameDir 'bin/x64_dx12' }
    elseif (Test-Path "$GameDir/bin/x64/Cyberpunk2077.exe") { $GameDir = Join-Path $GameDir 'bin/x64' }
    $existingRecord = Join-Path $GameDir 'intel-nr-install.json'
    if (Test-Path -LiteralPath $existingRecord) {
        $exe = (Get-Content -LiteralPath $existingRecord -Raw -Encoding UTF8 | ConvertFrom-Json).game
    } else {
        $exe = @('witcher3','Cyberpunk2077','ds','yysls','wwm') | Where-Object { Test-Path "$GameDir/$_.exe" } | Select-Object -First 1
        if (-not $exe) {
            $choices = @(Get-ChildItem -LiteralPath $GameDir -Filter '*.exe' -File)
            if ($choices.Count -ne 1) {
                throw '目录下有多个或没有 EXE，请直接选中游戏 EXE 文件路径。'
            }
            $exe = $choices[0].BaseName
        }
    }
}

$knownGame = $exe -in @('witcher3','Cyberpunk2077','ds','yysls','wwm','AzurPromilia')
if ($exe -eq 'witcher3' -and (Split-Path $GameDir -Leaf) -eq 'x64') {
    $dx12 = Join-Path (Split-Path $GameDir) 'x64_dx12'
    if (-not (Test-Path "$dx12/witcher3.exe")) { throw '巫师 3 请选择 bin/x64_dx12/witcher3.exe' }
    $GameDir = $dx12
}

$record = Join-Path $GameDir 'intel-nr-install.json'

if ($CollectLogs) {
    $report = Join-Path $LogRoot ('report-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    New-Item -ItemType Directory -Force -Path $report | Out-Null
    foreach ($rel in @('OptiScaler.log','OptiScaler.1.log','OptiScaler.ini','intel-nr-install.json','nr-intel/status.json','nr-intel/nr_stall.log')) {
        $src = Join-Path $GameDir $rel
        if (Test-Path -LiteralPath $src) {
            Copy-Item -LiteralPath $src -Destination (Join-Path $report ($rel.Replace('/', '_'))) -Force
        }
    }
    Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion,AdapterRAM | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $report 'gpu.json') -Encoding UTF8
    Copy-Item -LiteralPath $LogPath -Destination (Join-Path $report 'setup.log') -Force
    Compress-Archive -Path "$report/*" -DestinationPath "$report.zip" -Force
    Write-Host "诊断日志已导出：$report.zip"
    Stop-Transcript | Out-Null
    exit 0
}

if (Get-Process $exe -ErrorAction SilentlyContinue) {
    throw "请先退出正在运行的游戏进程 ($exe) 再安装或卸载。"
}

function Target([string]$rel) {
    $p = [IO.Path]::GetFullPath((Join-Path $GameDir $rel))
    $rootNorm = $GameDir.TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
    if (-not $p.StartsWith($rootNorm, [StringComparison]::OrdinalIgnoreCase)) {
        throw "非法目标路径: $rel"
    }
    return $p
}

if ($Uninstall) {
    if (-not (Test-Path -LiteralPath $record)) {
        throw "未找到安装记录：$record"
    }
    $receipt = Get-Content -LiteralPath $record -Raw -Encoding UTF8 | ConvertFrom-Json
    $createdDirs = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($f in $receipt.files) {
        $p = Target $f.path
        $parent = Split-Path -Parent $p
        if ($parent -and ($parent.TrimEnd('\') -ine $GameDir.TrimEnd('\'))) {
            [void]$createdDirs.Add($parent)
        }
        if ((Test-Path -LiteralPath $p) -and $f.PSObject.Properties['sha256'] -and ((Get-FileHash -LiteralPath $p).Hash -ine $f.sha256)) {
            Write-Host "保留用户修改过的文件: $($f.path)（原备份位于: $($receipt.backup)）"
            continue
        }
        if (Test-Path -LiteralPath $p) {
            Remove-Item -LiteralPath $p -Force
        }
        if ($f.existed) {
            $bakFile = Join-Path $receipt.backup $f.path
            if (-not (Test-Path -LiteralPath $bakFile)) {
                throw "缺少备份文件，无法恢复：$bakFile"
            }
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $p) | Out-Null
            Copy-Item -LiteralPath $bakFile -Destination $p -Force
        }
    }
    # Clean empty subdirectories created under GameDir (deepest first)
    $allSubDirs = @()
    foreach ($top in @('nr-intel','D3D12_Optiscaler','Licenses','plugins','OptiScaler')) {
        $tp = Join-Path $GameDir $top
        if (Test-Path -LiteralPath $tp) {
            $allSubDirs += Get-ChildItem -LiteralPath $tp -Recurse -Directory -ErrorAction SilentlyContinue
            $allSubDirs += Get-Item -LiteralPath $tp
        }
    }
    $sortedDirs = $allSubDirs | Group-Object FullName | ForEach-Object { $_.Group[0] } | Sort-Object { $_.FullName.Length } -Descending
    foreach ($d in $sortedDirs) {
        if (Test-Path -LiteralPath $d.FullName) {
            $items = @(Get-ChildItem -LiteralPath $d.FullName -Force -ErrorAction SilentlyContinue)
            if ($items.Count -eq 0) {
                Remove-Item -LiteralPath $d.FullName -Force
            }
        }
    }
    Remove-Item -LiteralPath $record -Force
    try {
        $regFile = Join-Path $env:LOCALAPPDATA 'IntelNR-A770\installed-games.json'
        if (Test-Path -LiteralPath $regFile) {
            $items = @(Get-Content -LiteralPath $regFile -Raw -Encoding UTF8 | ConvertFrom-Json)
            $kept = @($items | Where-Object { $null -ne $_ -and $_.PSObject.Properties.Match('gameDir').Count -gt 0 -and $_.gameDir -ine $GameDir })
            [IO.File]::WriteAllText($regFile, (ConvertTo-Json -InputObject $kept -Depth 5), (New-Object Text.UTF8Encoding($false)))
        }
    } catch {}
    Write-Host "已卸载并还原原有文件（原备份保留于: $($receipt.backup)）。"
    Stop-Transcript | Out-Null
    exit 0
}

if (Test-Path -LiteralPath $record) {
    throw "该游戏目录已安装过 Intel NR（$record）。请先卸载再重新安装。"
}
if ($GameDir -match '[^\x00-\x7F]') {
    Write-Host "警告：检测到游戏路径包含非英文字符 ($GameDir)。Intel NR 后端 (nrvk_bridge.dll) 需要纯英文路径才能正常读取 nr-intel\small\manifest，若 NR 未激活请将游戏移动到纯英文目录。" -ForegroundColor Yellow
}
if (-not [Environment]::Is64BitProcess -or [Environment]::OSVersion.Version.Major -lt 10) {
    throw '需要 64 位 Windows 10/11 与 64 位 PowerShell。'
}
if (-not (Test-Path "$env:WINDIR/System32/vulkan-1.dll")) {
    throw '未检测到 vulkan-1.dll，请先安装 Intel Arc 显卡驱动并重启系统。'
}

$payload = Join-Path $PackageDir 'payload'
$manifestPath = Join-Path $PackageDir 'PACKAGE-MANIFEST.json'
if (-not (Test-Path -LiteralPath $manifestPath)) {
    throw "缺少包清单：$manifestPath"
}
$manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json

$verifiedDriver = $null
$detectedDriver = $null
if ($manifest.PSObject.Properties['verified_environment'] -and $manifest.verified_environment -and
    $manifest.verified_environment.PSObject.Properties['driver']) {
    $verifiedDriver = [string]$manifest.verified_environment.driver
}
$intelGpus = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.PNPDeviceID -match 'VEN_8086' })
if ($intelGpus.Count -gt 0 -and $intelGpus[0].PSObject.Properties['DriverVersion']) {
    $detectedDriver = [string]$intelGpus[0].DriverVersion
}
if ($verifiedDriver -and $detectedDriver -and ($detectedDriver -ne $verifiedDriver)) {
    Write-Host "警告：当前 Intel 显卡驱动 ($detectedDriver) 与已验证基线 ($verifiedDriver) 不一致，如遇异常建议升级/核对驱动。" -ForegroundColor Yellow
}

Write-Host "校验安装包完整性 ($($manifest.files.Count) 个文件)..."
$payloadRoot = [IO.Path]::GetFullPath($payload).TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
foreach ($f in $manifest.files) {
    $relPath = $f.path.Replace('\', '/').TrimStart('/')
    if ($relPath -like 'payload/*') { $relPath = $relPath.Substring('payload/'.Length) }
    $p = [IO.Path]::GetFullPath((Join-Path $payload ($relPath.Replace('/', [IO.Path]::DirectorySeparatorChar))))
    if (-not $p.StartsWith($payloadRoot, [StringComparison]::OrdinalIgnoreCase)) {
        throw "非法载荷路径: $($f.path)"
    }
    if (-not (Test-Path -LiteralPath $p) -or ((Get-FileHash -LiteralPath $p).Hash -ine $f.sha256)) {
        throw "安装包文件损坏或哈希不一致: $($f.path)"
    }
}

if (-not $SkipPreflight) {
    $preExe = Join-Path $PackageDir 'preflight\NrOfflineCheck.exe'
    $preAssets = Join-Path $PackageDir 'preflight'
    $preDll = Join-Path $payload 'nr-intel\small\nrvk_bridge.dll'
    $preManifest = Join-Path $payload 'nr-intel\small\manifest'
    $preTmp = Join-Path $LogRoot 'tmp'
    $preOut = Join-Path $PackageDir ('preflight_run_' + (Get-Date -Format 'yyyyMMddHHmmssfff'))
    New-Item -ItemType Directory -Force -Path $preTmp | Out-Null
    $oldTemp = $env:TEMP; $oldTmp = $env:TMP
    try {
        $env:TEMP = $preTmp
        $env:TMP = $preTmp
        Write-Host '正在 Intel Arc A770 上执行 7 帧离线预检...'
        & $preExe $preDll $preManifest $preAssets $preOut 320 320 640 640 0 | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "离线预检失败 (exit=$LASTEXITCODE)，已中止写入游戏目录。"
        }
        $rcpt = Get-Content -LiteralPath (Join-Path $preOut 'receipt.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($rcpt.status -ne 'MULTIRES_COMPONENT_SEVEN_FRAME_PASS') {
            throw "离线预检状态异常：$($rcpt.status)"
        }
        Write-Host "离线预检通过: $($rcpt.status)"
    } finally {
        $env:TEMP = $oldTemp
        $env:TMP = $oldTmp
        if (Test-Path -LiteralPath $preOut) {
            Remove-Item -LiteralPath $preOut -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

$candidateProxies = @('dxgi.dll','winmm.dll','d3d12.dll','version.dll','winhttp.dll','dbghelp.dll','wininet.dll')
if ($ProxyDll -eq 'auto') {
    if ($exe -eq 'ds') {
        $proxy = 'winhttp.dll'
    } elseif ($exe -in @('yysls','wwm','b1-Win64-Shipping','b1','HTGame','AzurPromilia')) {
        $proxy = 'winmm.dll'
    } else {
        $proxy = 'dxgi.dll'
    }
    $optProxies = @(foreach ($name in $candidateProxies) {
        $cp = Join-Path $GameDir $name
        if (Test-Path -LiteralPath $cp) {
            $info = (Get-Item -LiteralPath $cp).VersionInfo
            if (($info.ProductName + ' ' + $info.FileDescription) -match 'OptiScaler') { $name }
        }
    })
    if ($optProxies.Count -eq 1) { $proxy = $optProxies[0] }
} else {
    $proxy = $ProxyDll
}

foreach ($other in $candidateProxies) {
    $op = Join-Path $GameDir $other
    if ($other -ne $proxy -and (Test-Path -LiteralPath $op)) {
        $info = (Get-Item -LiteralPath $op).VersionInfo
        if (($info.ProductName + ' ' + $info.FileDescription) -match 'OptiScaler') {
            $oldBk = Join-Path $GameDir ('intel-nr-backups\conflict-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
            New-Item -ItemType Directory -Force -Path $oldBk | Out-Null
            Move-Item -LiteralPath $op -Destination (Join-Path $oldBk $other) -Force
            Write-Host "已自动清理冲突的旧 OptiScaler 入口 DLL：$other（已备份至 $oldBk）" -ForegroundColor Yellow
        } else {
            Write-Host "注意：目录中已存在其他代理文件 $other（将保留）。若游戏启动异常，请通过 -ProxyDll 指定该名称。"
        }
    }
}

if ($exe -in @('re9','MonsterHunterWilds') -and -not (Test-Path -LiteralPath (Join-Path $GameDir 'dinput8.dll'))) {
    Write-Host '提示：检测到 Capcom RE 引擎新作，若未先安装 REFramework (dinput8.dll) 绕过反篡改可能会启动崩溃。' -ForegroundColor Yellow
}
if ((Test-Path -LiteralPath (Join-Path $GameDir 'ReShade.ini')) -or (Test-Path -LiteralPath (Join-Path $GameDir 'ReShade64.dll'))) {
    Write-Host '提示：检测到目录中已有 ReShade，请注意将 ReShade 面板热键与 OptiScaler (Home/Insert) 及代理 DLL 名称错开。' -ForegroundColor Yellow
}

$backup = Join-Path $GameDir ('intel-nr-backups\a770-small-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Force -Path $backup | Out-Null

$pluginDir = 'plugins'
if (Test-Path -LiteralPath (Join-Path $GameDir 'OptiScaler.ini')) {
    $oldIni = [IO.File]::ReadAllText((Join-Path $GameDir 'OptiScaler.ini'))
    $section = [regex]::Match($oldIni, '(?ims)^\[Plugins\][^\r\n]*\r?\n(.*?)(?=^\[|\z)')
    $pathSetting = [regex]::Match($section.Groups[1].Value, '(?im)^\s*Path\s*=\s*([^;\r\n]+)')
    if ($pathSetting.Success -and $pathSetting.Groups[1].Value.Trim() -notin @('auto','')) {
        $configured = $pathSetting.Groups[1].Value.Trim()
        $full = if ([IO.Path]::IsPathRooted($configured)) { [IO.Path]::GetFullPath($configured) } else { [IO.Path]::GetFullPath((Join-Path $GameDir $configured)) }
        $gdNorm = $GameDir.TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
        if ($full.StartsWith($gdNorm, [StringComparison]::OrdinalIgnoreCase)) {
            $pluginDir = $full.Substring($gdNorm.Length)
        } else {
            $pluginDir = $null
        }
    }
}

$actions = New-Object 'System.Collections.Generic.List[object]'
function Save([string]$rel) {
    $p = Target $rel
    $exists = Test-Path -LiteralPath $p
    if ($exists) {
        $b = Join-Path $backup $rel
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $b) | Out-Null
        Copy-Item -LiteralPath $p -Destination $b -Force
    }
    $actions.Add([pscustomobject]@{ path = $rel; existed = $exists })
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $p) | Out-Null
    return $p
}

try {
    foreach ($f in $manifest.files) {
        $srcRel = $f.path.Replace('\', '/').TrimStart('/')
        if ($srcRel -like 'payload/*') { $srcRel = $srcRel.Substring('payload/'.Length) }
        $rel = if ($srcRel -eq 'OptiScaler.dll') { $proxy } else { $srcRel }
        if ($srcRel -eq 'plugins/AmdSpoofing.asi') {
            if ($AttachMode -eq 'Builtin' -or -not $pluginDir) { continue }
            $rel = (Join-Path $pluginDir 'AmdSpoofing.asi').Replace('\', '/')
        }
        $relNorm = $rel.Replace('\', '/')
        $p = Save $relNorm
        Copy-Item -LiteralPath (Join-Path $payload ($srcRel.Replace('/', [IO.Path]::DirectorySeparatorChar))) -Destination $p -Force
        if ((Get-FileHash -LiteralPath $p).Hash -ine $f.sha256) {
            throw "安装校验失败：$relNorm"
        }
        if ($relNorm -eq 'OptiScaler.ini') {
            $ini = [IO.File]::ReadAllText($p)
            $ini = [regex]::Replace($ini, '(?im)^\s*IntelInputHeight\s*=.*$', "IntelInputHeight=$InputHeight")
            if ($MenuKey -eq 'Insert') {
                $ini = [regex]::Replace($ini, '(?im)^\s*ShortcutKey\s*=.*$', 'ShortcutKey=0x2D')
            }
            if ($exe -in @('yysls','wwm')) {
                $ini = [regex]::Replace($ini, '(?im)^\s*Dxgi\s*=.*$', 'Dxgi=false')
                if ($AttachMode -eq 'Enhanced' -or $ForceRegistrySpoof) {
                    $ini = $ini.Replace('[Spoofing]', "[Spoofing]`r`nTargetVendorId=0x8086`r`nRegistry=true`r`nUser32=true")
                }
            } elseif ($exe -in @('b1-Win64-Shipping','b1')) {
                $spoofAdd = "[Spoofing]`r`nTargetVendorId=0x8086`r`nRegistry=true"
                if ($ForceRegistrySpoof) { $spoofAdd += "`r`nUser32=true" }
                $ini = $ini.Replace('[Spoofing]', $spoofAdd)
                if ($AttachMode -eq 'Enhanced') {
                    Write-Host '提示：黑神话悟空建议伪装模式选 Builtin（仅内置伪装），可避免 Denuvo/注册表双重 Hook 导致打不开游戏。' -ForegroundColor Yellow
                }
            } elseif ($ForceRegistrySpoof) {
                $ini = $ini.Replace('[Spoofing]', "[Spoofing]`r`nTargetVendorId=0x8086`r`nRegistry=true`r`nUser32=true")
            }
            if ($exe -eq 'ds') {
                $ini = $ini.Replace('FGInput=dlssg', 'FGInput=upscaler')
            }
            [IO.File]::WriteAllText($p, $ini, (New-Object Text.UTF8Encoding($false)))
        }
    }

    foreach ($action in $actions) {
        $h = (Get-FileHash -LiteralPath (Target $action.path)).Hash
        $action | Add-Member -NotePropertyName sha256 -NotePropertyValue $h
    }
    $receipt = [ordered]@{
        version = $manifest.version
        game = $exe
        attach_mode = $AttachMode
        proxy = $proxy
        input_height = $InputHeight
        detected_driver = $detectedDriver
        verified_driver = $verifiedDriver
        backup = $backup
        files = @($actions.ToArray())
        menu_key = $MenuKey
        force_registry_spoof = [bool]$ForceRegistrySpoof
        installed_at = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
        host_sha256 = (Get-FileHash -LiteralPath (Target $proxy)).Hash
    }
    $receipt | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $record -Encoding UTF8
    try {
        $regDir = Join-Path $env:LOCALAPPDATA 'IntelNR-A770'
        New-Item -ItemType Directory -Force -Path $regDir | Out-Null
        $regFile = Join-Path $regDir 'installed-games.json'
        $existing = @()
        if (Test-Path -LiteralPath $regFile) {
            $parsed = Get-Content -LiteralPath $regFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($null -ne $parsed) { $existing = @($parsed | Where-Object { $null -ne $_ -and $_.PSObject.Properties.Match('gameDir').Count -gt 0 -and $_.gameDir -ine $GameDir }) }
        }
        $entry = [pscustomobject]@{
            gameDir = $GameDir
            exe = "$exe.exe"
            version = $manifest.version
            proxy = $proxy
            attachMode = $AttachMode
            menuKey = $MenuKey
            installedAt = $receipt.installed_at
        }
        $all = @($entry) + $existing
        [IO.File]::WriteAllText($regFile, (ConvertTo-Json -InputObject $all -Depth 5), (New-Object Text.UTF8Encoding($false)))
    } catch {}
} catch {
    foreach ($f in $actions) {
        $p = Target $f.path
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue }
        if ($f.existed) {
            $bf = Join-Path $backup $f.path
            if (Test-Path -LiteralPath $bf) { Copy-Item -LiteralPath $bf -Destination $p -Force }
        }
    }
    throw
}

Write-Host "已将 Intel NR A770 Small 版安装至: $GameDir"
Write-Host "入口代理: $proxy | 模型: Small (IntelNetworkModel=1) | 输入高度: $InputHeight | 挂载: $AttachMode"
Write-Host "启动 DX12 游戏并在设置中开启 DLSS/超分，按 Home 呼出 OptiScaler 菜单，左上角将默认显示帧率与模式信息。"
Write-Host "安装记录: $record"
Stop-Transcript | Out-Null
