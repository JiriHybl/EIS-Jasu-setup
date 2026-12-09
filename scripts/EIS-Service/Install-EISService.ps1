<# EIS Service - Intune Win32 install (PowerShell script installer, System, 64-bit) #>
$ErrorActionPreference = 'Stop'

# ---------- SETTINGS ----------
$ServiceName = 'MuzoJasuEisWindowsService'
$DisplayName = 'Muzo JASU EIS Windows Service'
$MuzoRoot    = 'C:\Muzo'
$TargetDir   = Join-Path $MuzoRoot 'Service'
$ServiceExe  = Join-Path $TargetDir 'MuzoJasuEisWindowsService.exe'
$EisDir      = Join-Path ${env:ProgramFiles(x86)} 'EIS'   # EIS program folder that receives app.ini
$LogDir      = "$env:ProgramData\Microsoft\IntuneManagementExtension\Logs"
# ------------------------------

$Source = (Get-Location).Path
if (-not (Test-Path (Join-Path $Source 'Service')) -and $PSScriptRoot) { $Source = $PSScriptRoot }

Start-Transcript -Path (Join-Path $LogDir 'EIS-Service-Install.log') -Append -Force | Out-Null
$exitCode = 0
try {
    Write-Output ('Source: {0} | 64-bit: {1} | Account: {2}' -f $Source, [Environment]::Is64BitProcess,
        [Security.Principal.WindowsIdentity]::GetCurrent().Name)

    # Stop existing service (update scenario)
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne 'Stopped') {
        Stop-Service -Name $ServiceName -Force
        $svc.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(60))
        Write-Output "Service $ServiceName stopped."
    }

    # Copy service files
    New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null
    robocopy (Join-Path $Source 'Service') $TargetDir /E /R:2 /W:5 /NP /NFL /NDL | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "Copy of Service folder failed (robocopy $LASTEXITCODE)" }
    if (-not (Test-Path $ServiceExe)) { throw "Service exe not found after copy: $ServiceExe" }
    Write-Output "Service files copied to $TargetDir"

    # Register or repair the service
    $binPath = '"{0}"' -f $ServiceExe
    $existing = Get-CimInstance Win32_Service -Filter ("Name='{0}'" -f $ServiceName) -ErrorAction SilentlyContinue
    if (-not $existing) {
        New-Service -Name $ServiceName -DisplayName $DisplayName -BinaryPathName $binPath -StartupType Automatic | Out-Null
        Write-Output "Service $ServiceName registered."
    }
    elseif ($existing.PathName -ne $binPath) {
        Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$ServiceName" -Name ImagePath -Value $binPath
        Write-Output ('Service path corrected (was: {0})' -f $existing.PathName)
    }
    Set-Service -Name $ServiceName -StartupType Automatic

    # Restart automatically on failure (60 s delay, counter reset after 1 day)
    & sc.exe failure $ServiceName reset= 86400 actions= restart/60000/restart/60000/restart/60000 | Out-Null

    # Copy app.ini to the EIS program folder (System has write access; the User-context Runtime install does not)
    $iniSrc = Join-Path $Source 'app.ini'
    if (-not (Test-Path $iniSrc)) { throw "app.ini not found in the package: $iniSrc" }
    New-Item -ItemType Directory -Path $EisDir -Force | Out-Null   # works also if EIS Runtime is not installed yet
    Copy-Item -Path $iniSrc -Destination $EisDir -Force
    Write-Output "app.ini copied to $EisDir"

    # Start and verify
    Start-Service -Name $ServiceName
    (Get-Service -Name $ServiceName).WaitForStatus('Running', [TimeSpan]::FromSeconds(60))
    Write-Output "Service $ServiceName is running."
}
catch {
    Write-Output ('ERROR at line {0}: {1}' -f $_.InvocationInfo.ScriptLineNumber, $_.Exception.Message)
    $exitCode = 1
}
finally {
    Stop-Transcript | Out-Null
}
exit $exitCode
