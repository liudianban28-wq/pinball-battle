# ============================================================
#  弹球对战 · 启动器（真正的逻辑在这里）
#  被 play.bat 调用。作用：找到 Godot 4.7.2 → 用它打开本目录工程
# ============================================================

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Definition

function Find-Godot {
    $cands = New-Object System.Collections.Generic.List[string]
    if ($env:GODOT) { $cands.Add($env:GODOT) }
    $cands.Add((Join-Path $env:LOCALAPPDATA 'GodotPortable\Godot_v4.7.2-stable_win64.exe'))
    $cands.Add((Join-Path $env:LOCALAPPDATA 'Programs\Godot\godot.exe'))
    $cands.Add((Join-Path $env:LOCALAPPDATA 'Godot\godot.exe'))
    $cands.Add('D:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe')
    $cands.Add('C:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe')
    $cands.Add('C:\Program Files\Godot\godot.exe')
    $cands.Add('C:\Program Files\Godot\Godot_v4.7.2-stable_win64.exe')
    $cands.Add('C:\Program Files (x86)\Godot\godot.exe')

    foreach ($p in $cands) {
        if ($p -and (Test-Path -LiteralPath $p)) { return $p }
    }
    foreach ($n in @('godot.exe', 'godot.windows.opt.tools.64.exe')) {
        $c = Get-Command $n -ErrorAction SilentlyContinue
        if ($c) { return $c.Source }
    }
    return $null
}

$exe = Find-Godot

if (-not $exe) {
    Write-Host ''
    Write-Host '  没找到 Godot 引擎。' -ForegroundColor Yellow
    Write-Host ''
    Write-Host '  这个游戏是 Godot 工程，需要一个 Godot 4.7.2 才能跑。'
    Write-Host '  （不是装不上，是这台机器还没装。）'
    Write-Host ''
    Write-Host '  [1] 自动下载引擎   约 82 MB，只下这一次，以后双击 play.bat 就能玩'
    Write-Host '  [2] 退出，我自己去官网装'
    Write-Host ''
    $ans = Read-Host '  输入 1 或 2 然后回车'

    if ($ans -ne '1') {
        Write-Host ''
        Write-Host '  官网：https://godotengine.org/download/windows/   要 4.7.2'
        Write-Host '  装好后双击 play.bat 即可；装在别处就设环境变量 GODOT 指过去。'
        Write-Host ''
        exit 0
    }

    $dir = Join-Path $env:LOCALAPPDATA 'GodotPortable'
    $zip = Join-Path $dir 'godot.zip'
    $url = 'https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_win64.exe.zip'
    try {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        Write-Host ''
        Write-Host '  [下载] 正在从 GitHub 拿 Godot 4.7.2（82 MB，慢慢等）...'
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $zip
        Write-Host '  [解压] ...'
        Expand-Archive -Path $zip -DestinationPath $dir -Force
        Remove-Item $zip -Force
    }
    catch {
        Write-Host ''
        Write-Host ("  [失败] " + $_.Exception.Message) -ForegroundColor Red
        Write-Host '         可能是网络断了，或者看不到 GitHub。'
        Write-Host '         手动办法：去 https://godotengine.org/download/windows/'
        Write-Host '         下 Godot 4.7.2 的 Windows 版，解压后设环境变量 GODOT 指过去。'
        exit 1
    }

    $exe = Join-Path $dir 'Godot_v4.7.2-stable_win64.exe'
    if (-not (Test-Path -LiteralPath $exe)) {
        Write-Host '  [失败] 下载完了但没找到解压出来的 exe。' -ForegroundColor Red
        exit 1
    }
    Write-Host '  [完成] 引擎已就位。'
}

# ── 版本对一下，不是 4.x 会白屏，先提醒 ──
try {
    $ver = (& $exe --version 2>$null | Select-Object -First 1)
    if ($ver -and ($ver -notmatch '^4\.')) {
        Write-Host ''
        Write-Host ("  警告：这个引擎版本是 " + $ver + "，工程要的是 4.7.2，可能打不开。") -ForegroundColor Yellow
        Write-Host ''
    }
}
catch { }

Write-Host ''
Write-Host ('  [启动] ' + $exe)
Write-Host '  第一次打开要等两三分钟，Godot 在重建导入缓存，不是卡死。'
Write-Host ''

Start-Process -FilePath $exe -ArgumentList @('--path', $root)
exit 0
