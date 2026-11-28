<#
    Счётчик процессорного времени кадра для слоя VIctory.

    Добавляет модуль crates/victory-gpu/src/cpumeter.rs и девять строк в
    draw.rs, host.rs и lib.rs. Выключен по умолчанию: включается переменной
    VICTORY_CPU_METER=1. Шейдеры не трогает — перекомпиляции не будет.

    Запуск:  powershell -NoProfile -ExecutionPolicy Bypass -File Apply-CpuMeter.ps1
    Откат:   тот же скрипт с -Undo
#>

[CmdletBinding()]
param(
    [string]$Root = 'D:\victory\VIctoryUnified-DLSS',
    [switch]$Undo
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

$src = Join-Path $Root 'crates\victory-gpu\src'
foreach ($f in @('lib.rs', 'draw.rs', 'host.rs')) {
    if (-not (Test-Path -LiteralPath (Join-Path $src $f))) {
        Write-Host "Не нашёл $src\$f — укажите папку слоя через -Root" -ForegroundColor Red
        exit 1
    }
}

$meterPath = Join-Path $src 'cpumeter.rs'

function Read-Text($p) { ([IO.File]::ReadAllText($p)).Replace("`r`n", "`n") }
function Write-Text($p, $t) { [IO.File]::WriteAllText($p, $t, (New-Object System.Text.UTF8Encoding $false)) }

# ─────────────────────────── откат ───────────────────────────

if ($Undo) {
    $n = 0
    foreach ($f in @('lib.rs', 'draw.rs', 'host.rs')) {
        $p = Join-Path $src $f
        $b = "$p.bak-cpumeter"
        if (Test-Path -LiteralPath $b) { Copy-Item $b $p -Force; $n++ }
    }
    if (Test-Path -LiteralPath $meterPath) { Remove-Item $meterPath -Force }
    Write-Host "Откат: восстановлено файлов $n, модуль удалён." -ForegroundColor Yellow
    Write-Host 'Теперь пересоберите: cargo build --release'
    exit 0
}

# ─────────────────────────── модуль ───────────────────────────

$meter = @'
//! (`VICTORY_CPU_METER=1`) Where a frame's time goes on the host's own CPU.
//!
//! The title's frames here are bound by the host's work, not by the card: the
//! time of a frame follows the number of draws almost exactly (one run of
//! 2026-11-28 on an RTX 4070 Ti SUPER: 3,271 draws at 35.8 ms, 5,380 at 42.3,
//! 7,631 at 47.2 — about 27 ms a frame before a single draw, plus 2.6 us
//! each). Nothing in the tree measured that: `VICTORY_PASS_TIMES` times the
//! card's passes and needs the diagnostics build. These are the host's own
//! times and work in a release one.
//!
//! The spans nest — `Bind` holds `Tables` — so read each as "of the frame",
//! never as shares that add up to it.
//!
//! Off by default. With the switch unset, [`span`] is one load of a
//! `OnceLock<bool>` and returns `None`; the guard it would return is the only
//! thing that reads the clock, so nothing is paid for leaving it off.

use std::sync::OnceLock;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::time::Instant;

/// A part of the frame the meter counts.
#[derive(Clone, Copy)]
pub(crate) enum Part {
    /// Everything a draw or dispatch binds before it runs.
    Bind = 0,
    /// The descriptor tables of that bind.
    Tables = 1,
    /// The pass over the heap's buffer views.
    HeapPass = 2,
    /// A draw, from the title's call to its end.
    Draw = 3,
    /// A dispatch, the same.
    Dispatch = 4,
    /// Showing the finished frame.
    Present = 5,
}

const N: usize = 6;
const NAMES: [&str; N] = ["bind", "of it tables", "heap pass", "draw", "dispatch", "present"];

static NS: [AtomicU64; N] = [const { AtomicU64::new(0) }; N];
static HITS: [AtomicU64; N] = [const { AtomicU64::new(0) }; N];

pub(crate) fn on() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| std::env::var_os("VICTORY_CPU_METER").is_some_and(|v| v == "1"))
}

/// Counts the time until it is dropped against `part`.
pub(crate) struct Span {
    part: usize,
    at: Instant,
}

impl Drop for Span {
    fn drop(&mut self) {
        NS[self.part].fetch_add(self.at.elapsed().as_nanos() as u64, Relaxed);
        HITS[self.part].fetch_add(1, Relaxed);
    }
}

/// `None` while the meter is off, so a call site costs one load.
pub(crate) fn span(part: Part) -> Option<Span> {
    if !on() {
        return None;
    }
    Some(Span { part: part as usize, at: Instant::now() })
}

/// The report for the frame lines, over `frames` frames; `None` while the
/// meter is off. Reading it clears the counters.
pub(crate) fn line(frames: f64) -> Option<String> {
    if !on() || frames <= 0.0 {
        return None;
    }
    let mut out = String::from(
        "host time a frame (VICTORY_CPU_METER=1; the spans nest, bind holds tables, so they do not add up):",
    );
    let mut counted = 0.0f64;
    for i in 0..N {
        let ns = NS[i].swap(0, Relaxed) as f64;
        let hits = HITS[i].swap(0, Relaxed) as f64;
        let ms = ns / 1e6 / frames;
        if i != Part::Tables as usize {
            counted += ms;
        }
        out.push_str(&format!(" {} {:.2} ms in {:.0} calls;", NAMES[i], ms, hits / frames));
    }
    out.push_str(&format!(" measured in all {counted:.2} ms a frame"));
    Some(out)
}
'@

# ─────────────────────────── правки ───────────────────────────

$edits = @{
    'lib.rs' = @(
        @{
            old = "#[cfg(windows)]`nmod compose;`npub mod console;"
            new = "#[cfg(windows)]`nmod compose;`npub mod console;`n// (VICTORY_CPU_METER) where a frame's time goes on the host's own CPU`n#[cfg(windows)]`nmod cpumeter;"
        }
    )
    'draw.rs' = @(
        @{
            old = "    pub(crate) fn bind(&mut self, list: &HostList, p: &HostPipeline, compute: bool) -> bool {`n        // (Coder W, diagnostics) Where a bind's time goes"
            new = "    pub(crate) fn bind(&mut self, list: &HostList, p: &HostPipeline, compute: bool) -> bool {`n        let _cpu = crate::cpumeter::span(crate::cpumeter::Part::Bind);`n        // (Coder W, diagnostics) Where a bind's time goes"
        },
        @{
            old = "    ) -> Few<(u8, u32), 16> {`n        let mut ts = TableSplit::begin();"
            new = "    ) -> Few<(u8, u32), 16> {`n        let _cpu = crate::cpumeter::span(crate::cpumeter::Part::Tables);`n        let mut ts = TableSplit::begin();"
        },
        @{
            old = "    fn heap_buffers(&self, list: &HostList) -> Option<u64> {`n        let heap = self"
            new = "    fn heap_buffers(&self, list: &HostList) -> Option<u64> {`n        let _cpu = crate::cpumeter::span(crate::cpumeter::Part::HeapPass);`n        let heap = self"
        },
        @{
            old = "        self.window = None;`n        #[cfg(feature = `"diagnostics`")]`n        self.trace(`"draw`", vertices, first);"
            new = "        let _cpu = crate::cpumeter::span(crate::cpumeter::Part::Draw);`n        self.window = None;`n        #[cfg(feature = `"diagnostics`")]`n        self.trace(`"draw`", vertices, first);"
        },
        @{
            old = "        self.window = None;`n        #[cfg(feature = `"diagnostics`")]`n        self.trace(`"indexed`", indices, first);"
            new = "        let _cpu = crate::cpumeter::span(crate::cpumeter::Part::Draw);`n        self.window = None;`n        #[cfg(feature = `"diagnostics`")]`n        self.trace(`"indexed`", indices, first);"
        },
        @{
            old = "        // It may write the arguments a window holds clamped.`n        self.window = None;"
            new = "        let _cpu = crate::cpumeter::span(crate::cpumeter::Part::Dispatch);`n        // It may write the arguments a window holds clamped.`n        self.window = None;"
        }
    )
    'host.rs' = @(
        @{
            old = "    pub(crate) fn present(&self, texture: &ID3D12Resource, state: u32, frame: u64) -> Option<bool> {`n        self.present_planes(texture, state, None, frame)"
            new = "    pub(crate) fn present(&self, texture: &ID3D12Resource, state: u32, frame: u64) -> Option<bool> {`n        let _cpu = crate::cpumeter::span(crate::cpumeter::Part::Present);`n        self.present_planes(texture, state, None, frame)"
        },
        @{
            old = "                crate::descriptor::host::KEPT_VIEWS.load(Ordering::Relaxed)`n            );"
            new = "                crate::descriptor::host::KEPT_VIEWS.load(Ordering::Relaxed)`n            );`n            if let Some(cpu) = crate::cpumeter::line(frames) {`n                tracing::info!(`"{cpu}`");`n            }"
        }
    )
}

# ─────────── проверка якорей до единой записи ───────────

$texts = @{}
$fail = $false
foreach ($f in $edits.Keys) {
    $p = Join-Path $src $f
    $t = Read-Text $p
    if ($t -match 'cpumeter') {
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

# ─────────────────────────── запись ───────────────────────────

foreach ($f in $edits.Keys) {
    $p = Join-Path $src $f
    Copy-Item $p "$p.bak-cpumeter" -Force
    $t = $texts[$f]
    foreach ($e in $edits[$f]) { $t = $t.Replace($e.old, $e.new) }
    Write-Text $p $t
    Write-Host "$f : изменён" -ForegroundColor Green
}
Write-Text $meterPath $meter
Write-Host 'cpumeter.rs : создан' -ForegroundColor Green

Write-Host ''
Write-Host 'Готово. Дальше:' -ForegroundColor Cyan
Write-Host "  cd $Root"
Write-Host '  cargo build --release'
Write-Host ''
Write-Host 'Потом добавить в scripts\play-3070.ps1 строку:'
Write-Host "    VICTORY_CPU_METER            = '1'"
Write-Host 'и запустить игру. Раз в пять секунд в журнал пойдёт строка'
Write-Host '"host time a frame".'
