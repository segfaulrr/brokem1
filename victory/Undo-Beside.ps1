$f = 'D:\victory\VIctoryUnified-DLSS\scripts\play-3070.ps1'
if (-not (Test-Path -LiteralPath "$f.bak-beside")) { throw 'нет запасной копии' }
Copy-Item -LiteralPath "$f.bak-beside" -Destination $f -Force
'откатил'
