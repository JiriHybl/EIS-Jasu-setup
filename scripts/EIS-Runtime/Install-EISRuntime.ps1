<# EIS Runtime - Intune Win32 install (PowerShell script installer, System, 64-bit) #>
$ErrorActionPreference = 'Stop'

# ---------- SETTINGS ----------
$MsiFile         = 'EIS-Runtime.msi'
$EisProcessNames = @('EIS')
$ServiceName     = 'MuzoJasuEisWindowsService'   # stopped during upgrade, restarted after
$EisDirs         = @("${env:ProgramFiles(x86)}\EIS", "$env:ProgramW6432\EIS")
$LogDir          = "$env:ProgramData\Microsoft\IntuneManagementExtension\Logs"
# ------------------------------

$Source = (Get-Location).Path
if (-not (Test-Path (Join-Path $Source $MsiFile)) -and $PSScriptRoot) { $Source = $PSScriptRoot }

Start-Transcript -Path (Join-Path $LogDir 'EIS-Runtime-Install.log') -Append -Force | Out-Null
$exitCode = 0
$restartService = $false

try {
    Write-Output ('Source: {0} | 64-bit: {1} | Account: {2}' -f $Source, [Environment]::Is64BitProcess,
        [Security.Principal.WindowsIdentity]::GetCurrent().Name)

    # Stop app and (if present) the service before install/upgrade
    Get-Process -Name $EisProcessNames -ErrorAction SilentlyContinue | Stop-Process -Force
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne 'Stopped') {
        Stop-Service -Name $ServiceName -Force
        $svc.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(60))
        $restartService = $true
        Write-Output "Service $ServiceName stopped for upgrade."
    }

    # Install MSI per-machine
    $msi = Join-Path $Source $MsiFile
    if (-not (Test-Path $msi)) { throw "MSI not found: $msi" }
    $msiLog  = Join-Path $LogDir 'EIS-Runtime-msi.log'
    $msiArgs = '/i "{0}" ALLUSERS=1 /qn /norestart /l*v "{1}"' -f $msi, $msiLog
    Write-Output "msiexec $msiArgs"

    $p = Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" -ArgumentList $msiArgs -Wait -PassThru
    Write-Output "msiexec exit code: $($p.ExitCode)"

    if ($p.ExitCode -eq 1618) { $exitCode = 1618; throw 'Another installation is in progress (1618) - Intune will retry.' }
    if ($p.ExitCode -notin 0, 1707, 1641, 3010) { throw "MSI failed ($($p.ExitCode)) - see $msiLog" }
    if ($p.ExitCode -in 1641, 3010) { $exitCode = 3010 }

    # Copy app.ini to EIS program folder
    $eisDir = $EisDirs | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $eisDir) { throw ('EIS program folder not found in: {0}' -f ($EisDirs -join ', ')) }
    Copy-Item -Path (Join-Path $Source 'app.ini') -Destination $eisDir -Force
    Write-Output "app.ini copied to $eisDir"

    if ($restartService) {
        Start-Service -Name $ServiceName
        Write-Output "Service $ServiceName restarted."
    }
}
catch {
    Write-Output ('ERROR at line {0}: {1}' -f $_.InvocationInfo.ScriptLineNumber, $_.Exception.Message)
    if ($exitCode -in 0, 3010) { $exitCode = 1 }
}
finally {
    Stop-Transcript | Out-Null
}
exit $exitCode
