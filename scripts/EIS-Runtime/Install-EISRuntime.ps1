<# EIS Runtime - Intune Win32 install (PowerShell script installer, USER context) #>
$ErrorActionPreference = 'Stop'

# ---------- SETTINGS ----------
$MsiFile         = 'EIS-Runtime.msi'
$IniFile         = 'app.ini'
$EisProcessNames = @('EIS')
$EisDirs         = @("$env:LOCALAPPDATA\Programs\EIS", "$env:LOCALAPPDATA\EIS",
                     "${env:ProgramFiles(x86)}\EIS", "$env:ProgramW6432\EIS")
$LogDir          = Join-Path $env:LOCALAPPDATA 'EIS-Intune\Logs'   # users cannot write to the IME Logs folder
# ------------------------------

$exitCode = 0
$step = 'log'
try {
    New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
    Start-Transcript -Path (Join-Path $LogDir 'EIS-Runtime-Install.log') -Append -Force | Out-Null
} catch { }   # never fail the install because of logging

$Source = (Get-Location).Path
if (-not (Test-Path (Join-Path $Source $MsiFile)) -and $PSScriptRoot) { $Source = $PSScriptRoot }

try {
    Write-Output ('Source: {0} | User: {1} | 64-bit: {2}' -f $Source,
        [Security.Principal.WindowsIdentity]::GetCurrent().Name, [Environment]::Is64BitProcess)
    Get-ChildItem -Path $Source | ForEach-Object { Write-Output ('  content: {0}' -f $_.Name) }

    $step = 'check'
    $msi = Join-Path $Source $MsiFile
    $ini = Join-Path $Source $IniFile
    if (-not (Test-Path $msi)) { $exitCode = 2; throw "MSI not found: $msi" }
    if (-not (Test-Path $ini)) { $exitCode = 3; throw "app.ini not found: $ini" }

    $step = 'stop'
    Get-Process -Name $EisProcessNames -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

    $step = 'msi'
    $msiLog  = Join-Path $LogDir 'EIS-Runtime-msi.log'
    $msiArgs = '/i "{0}" /qn /norestart /l*v "{1}"' -f $msi, $msiLog
    Write-Output "msiexec $msiArgs"
    $p = Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" -ArgumentList $msiArgs -Wait -PassThru
    Write-Output "msiexec exit code: $($p.ExitCode)"
    if ($p.ExitCode -notin 0, 1707, 1641, 3010) { $exitCode = $p.ExitCode; throw "MSI failed ($($p.ExitCode)) - see $msiLog" }
    if ($p.ExitCode -in 1641, 3010) { $exitCode = 3010 }

    $step = 'appini'
    $eisDir = $EisDirs | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $eisDir) {
        $eisDir = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -like '*EIS*' -and $_.InstallLocation -and (Test-Path $_.InstallLocation) } |
            Select-Object -ExpandProperty InstallLocation -First 1
    }
    if (-not $eisDir) { $exitCode = 4; throw ('EIS program folder not found in {0} or HKCU Uninstall' -f ($EisDirs -join ', ')) }
    try {
        Copy-Item -Path $ini -Destination $eisDir -Force
        Write-Output "app.ini copied to $eisDir"
    } catch {
        Write-Output "WARNING: cannot write to $eisDir as user - app.ini is copied by the EIS Service package (System)."
    }
}
catch {
    Write-Output ('ERROR in step {0}, line {1}: {2}' -f $step, $_.InvocationInfo.ScriptLineNumber, $_.Exception.Message)
    if ($exitCode -in 0, 3010) { $exitCode = 1 }
}
finally {
    try { Stop-Transcript | Out-Null } catch { }
}
exit $exitCode
