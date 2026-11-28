<#
    Установщик Victory Launcher.
    Спрашивает папку пака, кладёт в неё launcher и запускает.
#>
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

$base = 'https://raw.githubusercontent.com/segfaulrr/brokem1/claude/crez-engineering-spec-4qhchj/victory/launcher'
$files = 'Start-Launcher.cmd', 'Victory-Launcher.ps1', 'index.html', 'README.txt'

Write-Host ''
Write-Host '  Victory Launcher — установка' -ForegroundColor Magenta
Write-Host ''

# Папку можно передать доводом, иначе спрашиваем.
$root = ''
if ($args.Count -ge 1) { $root = [string]$args[0] }

if (-not $root) {
    Write-Host '  Сейчас откроется окно выбора папки.' -ForegroundColor Gray
    Write-Host '  Укажите папку пака: ту, где лежит victory*.exe или папка scripts.' -ForegroundColor Gray
    Write-Host '  Если окно не видно — поищите его на панели задач.' -ForegroundColor DarkGray
    Write-Host ''
    try {
        $sh = New-Object -ComObject Shell.Application
        $f = $sh.BrowseForFolder(0, 'Папка пака VIctory (где victory.exe или scripts)', 0)
        if ($f) { $root = [string]$f.Self.Path }
    } catch { }
}

if (-not $root) {
    Write-Host '  Папка не выбрана. Установка отменена.' -ForegroundColor Yellow
    return
}
if (-not (Test-Path -LiteralPath $root)) {
    Write-Host "  Нет такой папки: $root" -ForegroundColor Red
    return
}

# Проверим, что это действительно пак, но не будем на этом настаивать.
$looksRight = $false
foreach ($probe in @('scripts', 'victory.exe', 'target\release')) {
    if (Test-Path -LiteralPath (Join-Path $root $probe)) { $looksRight = $true }
}
if (-not $looksRight) {
    $any = Get-ChildItem -LiteralPath $root -Filter 'victory*.exe' -File -ErrorAction SilentlyContinue
    if ($any) { $looksRight = $true }
}
if (-not $looksRight) {
    Write-Host "  Внимание: в $root не видно ни scripts, ни victory*.exe." -ForegroundColor Yellow
    Write-Host '  Ставлю всё равно — путь можно будет указать внутри лаунчера.' -ForegroundColor DarkGray
}

$dst = Join-Path $root 'launcher'
New-Item -ItemType Directory -Path $dst -Force | Out-Null
Write-Host "  Папка: $dst" -ForegroundColor Gray
Write-Host ''

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$bad = 0
foreach ($n in $files) {
    $to = Join-Path $dst $n
    try {
        Invoke-WebRequest "$base/$n" -OutFile $to -UseBasicParsing -TimeoutSec 60
        $size = (Get-Item -LiteralPath $to).Length
        Write-Host ('  {0,-22} {1,8} байт' -f $n, $size) -ForegroundColor Green
    } catch {
        $bad++
        Write-Host ('  {0,-22} ошибка: {1}' -f $n, $_.Exception.Message) -ForegroundColor Red
    }
}

# Снимаем метку «файл скачан из интернета»: без этого Windows иногда
# отказывается выполнять скрипт и просто закрывает окно.
foreach ($n in $files) {
    try { Unblock-File -LiteralPath (Join-Path $dst $n) -ErrorAction SilentlyContinue } catch { }
}

if ($bad -gt 0) {
    Write-Host ''
    Write-Host '  Часть файлов не скачалась. Проверьте интернет и запустите ещё раз.' -ForegroundColor Red
    return
}

Write-Host ''
Write-Host '  Готово. Запускаю.' -ForegroundColor Cyan
Write-Host '  В следующий раз открывайте Start-Launcher.cmd из этой папки.' -ForegroundColor DarkGray
Write-Host ''
Start-Process -FilePath (Join-Path $dst 'Start-Launcher.cmd')
