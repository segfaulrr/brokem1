# Включает в play-3070.ps1 те правки из сборки RTX 5070, которые наш код уже
# понимает: запись и копирование в охраняемую память рядом с охраной, рабочие
# потоки, ждущие наяву, и его подачу текстур. Откат: Undo-Beside.ps1.
$f = 'D:\victory\VIctoryUnified-DLSS\scripts\play-3070.ps1'
if (-not (Test-Path -LiteralPath $f)) { throw "не нашёл $f" }
if (Get-Process victory -ErrorAction SilentlyContinue) { throw 'игра запущена, закрой её' }
Copy-Item -LiteralPath $f -Destination "$f.bak-beside" -Force
$lines = [IO.File]::ReadAllLines($f)
$add = @(
    "    VICTORY_STORE_BESIDE         = '1'",
    "    VICTORY_COPY_BESIDE          = '1'",
    "    VICTORY_WIDE_SPIN            = '100'",
    "    VICTORY_THIN                 = '1'",
    "    VICTORY_RIPE_BLOCKS          = '0'",
    "    VICTORY_TEXTURE_CATCHUP      = '0'",
    "    VICTORY_TEXTURE_STAGE_MS     = '16'"
)
$have = @()
foreach ($l in $lines) { if ($l -match '^\s*(VICTORY_[A-Z0-9_]+)\s*=') { $have += $Matches[1] } }
$add = @($add | Where-Object { $have -notcontains ($_ -replace '^\s*(VICTORY_[A-Z0-9_]+).*$', '$1') })
if ($add.Count -eq 0) { "всё уже стоит, менять нечего"; return }
$at = -1
for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^\s*\$set\s*=\s*\[ordered\]@\{') { $at = $i; break } }
if ($at -lt 0) { throw 'не нашёл таблицу $set' }
$out = @($lines[0..$at]) + $add + @($lines[($at + 1)..($lines.Count - 1)])
[IO.File]::WriteAllLines($f, $out, (New-Object Text.UTF8Encoding $true))
$tok = $null; $er = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$tok, [ref]$er)
if ($er.Count) {
    Copy-Item -LiteralPath "$f.bak-beside" -Destination $f -Force
    throw "синтаксис сломался, откатил: $($er[0].Message)"
}
"добавлено строк: $($add.Count). Старый файл: $f.bak-beside"
