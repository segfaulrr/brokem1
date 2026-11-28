<#
    Зонд половинок для слоя VIctory.

    Отвечает на вопрос, почему хост не делает беззнаковый двойник на местах,
    где шейдер гоняет 16-битные половинки (механизм fxceless #927, из-за
    которого на NVIDIA пятнистые лица). Считает, на каком именно шаге всё
    обрывается, и печатает первые двенадцать случаев с причиной.

    Выключен по умолчанию: включается переменной VICTORY_HALF_PROBE=1.
    Трогает только victory-gpu, кэш шейдеров не сбрасывает.

    Запуск:  powershell -NoProfile -ExecutionPolicy Bypass -File Apply-HalfProbe.ps1
    Откат:   тот же скрипт с -Undo
#>

[CmdletBinding()]
param(
    [string]`$Root = 'D:\victory\VIctoryUnified-DLSS',
    [switch]$Undo
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

$src = Join-Path $Root 'crates\victory-gpu\src'
foreach ($f in @('draw.rs', 'host.rs')) {
    if (-not (Test-Path -LiteralPath (Join-Path $src $f))) {
        Write-Host "Не нашёл $src\$f — укажите папку слоя через -Root" -ForegroundColor Red
        exit 1
    }
}

function Read-Text($p) { ([IO.File]::ReadAllText($p)).Replace("`r`n", "`n") }
function Write-Text($p, $t) { [IO.File]::WriteAllText($p, $t, (New-Object System.Text.UTF8Encoding $false)) }

if ($Undo) {
    $n = 0
    foreach ($f in @('draw.rs', 'host.rs')) {
        $p = Join-Path $src $f
        $b = "$p.bak-halfprobe"
        if (Test-Path -LiteralPath $b) { Copy-Item $b $p -Force; $n++ }
    }
    Write-Host "Откат: восстановлено файлов $n." -ForegroundColor Yellow
    Write-Host 'Теперь пересоберите: cargo build --release'
    exit 0
}

$edits = @{
    'draw.rs' = @(
        @{
            old = "        let half: Vec<(u8, u32)> = HALF_PLACES.with_borrow(|h| h.clone());`n        for &(slot, at) in &half {`n            let Some(&Root::Table(table)) = self.roots_ref(compute).get(usize::from(slot)) else {`n                continue;`n            };`n            let Some(view) = crate::descriptor::view(table + u64::from(at) * 4) else {`n                continue;`n            };`n            if crate::descriptor::host::half_view(&view).is_some() {`n                fresh[usize::from(slot / 64)] |= 1u64 << (slot % 64);`n            } else if let Some(format) = crate::descriptor::host::half_inexact(&view) {"
            new = "        let half: Vec<(u8, u32)> = HALF_PLACES.with_borrow(|h| h.clone());`n        for &(slot, at) in &half {`n            HALF_PROBE[0].fetch_add(1, Ordering::Relaxed);`n            let Some(&Root::Table(table)) = self.roots_ref(compute).get(usize::from(slot)) else {`n                HALF_PROBE[1].fetch_add(1, Ordering::Relaxed);`n                half_probe_note(slot, at, `"its root parameter holds no table`");`n                continue;`n            };`n            let Some(view) = crate::descriptor::view(table + u64::from(at) * 4) else {`n                HALF_PROBE[2].fetch_add(1, Ordering::Relaxed);`n                half_probe_note(slot, at, `"nothing is written at its place in the table`");`n                continue;`n            };`n            if crate::descriptor::host::half_view(&view).is_some() {`n                HALF_PROBE[3].fetch_add(1, Ordering::Relaxed);`n                fresh[usize::from(slot / 64)] |= 1u64 << (slot % 64);`n            } else if let Some(format) = crate::descriptor::host::half_inexact(&view) {`n                HALF_PROBE[4].fetch_add(1, Ordering::Relaxed);`n                half_probe_note(slot, at, `"its format is one the console converts`");"
        },
        @{
            old = "                    `"a shader moves a buffer's 16-bit channels as integers through a view whose values the console converts: they are read and written unconverted`"`n                );`n            }`n        }"
            new = "                    `"a shader moves a buffer's 16-bit channels as integers through a view whose values the console converts: they are read and written unconverted`"`n                );`n            } else {`n                HALF_PROBE[5].fetch_add(1, Ordering::Relaxed);`n                half_probe_view(slot, at, &view);`n            }`n        }"
        },
        @{
            old = "pub(crate) static HALF_VIEWS_SHOWN: AtomicU64 = AtomicU64::new(0);`n"
            new = "pub(crate) static HALF_VIEWS_SHOWN: AtomicU64 = AtomicU64::new(0);`n`n/// (``VICTORY_HALF_PROBE=1``) Why a half place gets no unsigned twin, since the start:`n/// 0 places looked at, 1 the root parameter holds no table, 2 nothing is written at the`n/// place, 3 a twin was made, 4 a format the console converts, 5 a view of no twinnable`n/// kind. Off by default.`npub(crate) static HALF_PROBE: [AtomicU64; 6] = [const { AtomicU64::new(0) }; 6];`n`n/// (``VICTORY_HALF_PROBE=1``) Whether the half-place probe says why.`nfn half_probe_on() -> bool {`n    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();`n    *ON.get_or_init(|| std::env::var_os(`"VICTORY_HALF_PROBE`").is_some_and(|v| v == `"1`"))`n}`n`n/// (``VICTORY_HALF_PROBE=1``) The first twelve half places that got no twin, with the reason.`nfn half_probe_note(slot: u8, at: u32, why: &str) {`n    static NOTES: AtomicU64 = AtomicU64::new(0);`n    if !half_probe_on() || NOTES.fetch_add(1, Ordering::Relaxed) >= 12 {`n        return;`n    }`n    tracing::info!(slot, at, why, `"a half place gets no unsigned twin`");`n}`n`n/// (``VICTORY_HALF_PROBE=1``) The first twelve views at a half place that is no buffer view`n/// of a 16-bit format, as the host sees them.`nfn half_probe_view(slot: u8, at: u32, view: &crate::descriptor::View) {`n    static VIEWS: AtomicU64 = AtomicU64::new(0);`n    if !half_probe_on() || VIEWS.fetch_add(1, Ordering::Relaxed) >= 12 {`n        return;`n    }`n    tracing::info!(slot, at, view = ?view, `"a half place holds a view of no twinnable kind`");`n}`n`n/// (``VICTORY_HALF_PROBE=1``) The report line; ``None`` while the probe is off.`npub(crate) fn half_probe_line() -> Option<String> {`n    if !half_probe_on() {`n        return None;`n    }`n    let n: Vec<u64> = HALF_PROBE.iter().map(|c| c.load(Ordering::Relaxed)).collect();`n    Some(format!(`n        `"half places (VICTORY_HALF_PROBE=1), since the start: {} looked at; no table at the root parameter {}; nothing written at the place {}; unsigned twin made {}; a format the console converts {}; a view of no twinnable kind {}`",`n        n[0], n[1], n[2], n[3], n[4], n[5]`n    ))`n}`n"
        },
    )
    'host.rs' = @(
        @{
            old = "                crate::descriptor::host::KEPT_VIEWS.load(Ordering::Relaxed)`n            );"
            new = "                crate::descriptor::host::KEPT_VIEWS.load(Ordering::Relaxed)`n            );`n            if let Some(half) = crate::draw::half_probe_line() {`n                tracing::info!(`"{half}`");`n            }"
        },
    )
}

$texts = @{}
$fail = $false
foreach ($f in $edits.Keys) {
    $p = Join-Path $src $f
    $t = Read-Text $p
    if ($t -match 'HALF_PROBE') {
        Write-Host "$f : уже применено" -ForegroundColor Yellow
        exit 0
    }
    foreach ($e in $edits[$f]) {
        $c = ([regex]::Matches($t, [regex]::Escape($e.old))).Count
        if ($c -ne 1) {
            Write-Host "$f : якорь встречается $c раз, ожидалась 1" -ForegroundColor Red
            Write-Host ("    " + ($e.old -split "`n")[0]) -ForegroundColor DarkGray
            $fail = $true
        }
    }
    $texts[$f] = $t
}
if ($fail) {
    Write-Host 'Ничего не изменено. Версия файлов отличается от той, под которую сделан патч.' -ForegroundColor Red
    exit 1
}

foreach ($f in $edits.Keys) {
    $p = Join-Path $src $f
    Copy-Item $p "$p.bak-halfprobe" -Force
    $t = $texts[$f]
    foreach ($e in $edits[$f]) { $t = $t.Replace($e.old, $e.new) }
    Write-Text $p $t
    Write-Host "$f : изменён" -ForegroundColor Green
}

Write-Host ''
Write-Host 'Готово. Дальше:' -ForegroundColor Cyan
Write-Host "  cd $Root"
Write-Host '  cargo build --release'
Write-Host ''
Write-Host 'Потом добавить в scripts\play-3070.ps1 строку:'
Write-Host "    VICTORY_HALF_PROBE           = '1'"
Write-Host 'и один раз зайти в игру на минуту. В журнал пойдёт строка "half places".'
