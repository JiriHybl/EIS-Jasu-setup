<# EIS Runtime - Intune Win32 install (PowerShell script installer, USER context) #>
$ErrorActionPreference = 'Stop'

# ---------- SETTINGS ----------
$MsiFile         = 'EIS-Runtime.msi'
$EisProcessNames = @('EIS')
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
    if (-not (Test-Path $msi)) { $exitCode = 2; throw "MSI not found: $msi" }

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

    # app.ini is NOT handled here: the user cannot write to the EIS program folder.
    # The EIS Service package (System) copies it.
}
catch {
    Write-Output ('ERROR in step {0}, line {1}: {2}' -f $step, $_.InvocationInfo.ScriptLineNumber, $_.Exception.Message)
    if ($exitCode -in 0, 3010) { $exitCode = 1 }
}
finally {
    try { Stop-Transcript | Out-Null } catch { }
}
exit $exitCode
