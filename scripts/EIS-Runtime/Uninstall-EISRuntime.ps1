<# EIS Runtime - Intune Win32 uninstall (PowerShell script installer, USER context) #>
# ---------- SETTINGS ----------
$ProductCode     = '{PUT-PRODUCT-CODE-HERE}'   # leave as is to look up by name
$DisplayNameLike = '*EIS*'
$LogDir          = Join-Path $env:LOCALAPPDATA 'EIS-Intune\Logs'
# ------------------------------

New-Item -ItemType Directory -Path $LogDir -Force -ErrorAction SilentlyContinue | Out-Null

if ($ProductCode -notmatch '^\{[0-9A-Fa-f-]{36}\}$') {
    $ProductCode = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
                                    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                                    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -like $DisplayNameLike -and $_.PSChildName -match '^\{[0-9A-Fa-f-]{36}\}$' } |
        Select-Object -ExpandProperty PSChildName -First 1
    if (-not $ProductCode) { exit 0 }   # not installed
}

$msiArgs = '/x {0} /qn /norestart /l*v "{1}"' -f $ProductCode, (Join-Path $LogDir 'EIS-Runtime-msi-uninstall.log')
$p = Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" -ArgumentList $msiArgs -Wait -PassThru
if ($p.ExitCode -eq 1605) { exit 0 }   # not installed for this user
exit $p.ExitCode
