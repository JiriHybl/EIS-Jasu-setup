# ---------- SETTINGS ----------
$ProductCode     = '{PUT-PRODUCT-CODE-HERE}'
$ExpectedIniHash = ''   # optional: (Get-FileHash .\app.ini).Hash - forces re-install when app.ini changes
$EisDirs         = @("${env:ProgramFiles(x86)}\EIS", "$env:ProgramW6432\EIS")
# ------------------------------

$msiKeys = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$ProductCode",
           "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\$ProductCode"
$msiInstalled = $msiKeys | Where-Object { Test-Path $_ }

$ini = $EisDirs | ForEach-Object { Join-Path $_ 'app.ini' } | Where-Object { Test-Path $_ } | Select-Object -First 1
$iniOk = $ini -and (-not $ExpectedIniHash -or (Get-FileHash $ini).Hash -eq $ExpectedIniHash)

if ($msiInstalled -and $iniOk) { Write-Output 'EIS Runtime and app.ini detected'; exit 0 }
exit 1
