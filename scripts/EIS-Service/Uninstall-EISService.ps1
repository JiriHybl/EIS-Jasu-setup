<# EIS Service - Intune Win32 uninstall #>
$ErrorActionPreference = 'Stop'

$ServiceName = 'MuzoJasuEisWindowsService'
$MuzoRoot    = 'C:\Muzo'
$TargetDir   = Join-Path $MuzoRoot 'Service'
$LogDir      = "$env:ProgramData\Microsoft\IntuneManagementExtension\Logs"

Start-Transcript -Path (Join-Path $LogDir 'EIS-Service-Uninstall.log') -Append -Force | Out-Null
$exitCode = 0
try {
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if ($svc) {
        if ($svc.Status -ne 'Stopped') {
            Stop-Service -Name $ServiceName -Force
            $svc.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(60))
        }
        & sc.exe delete $ServiceName | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "sc.exe delete failed ($LASTEXITCODE)" }
        Write-Output "Service $ServiceName removed."
    }

    Start-Sleep -Seconds 3   # let the service process release file locks
    Remove-Item -Path $TargetDir -Recurse -Force -ErrorAction SilentlyContinue
    if ((Test-Path $MuzoRoot) -and -not (Get-ChildItem $MuzoRoot -Force)) { Remove-Item $MuzoRoot -Force }
    Write-Output 'Service files removed.'
}
catch {
    Write-Output ('ERROR at line {0}: {1}' -f $_.InvocationInfo.ScriptLineNumber, $_.Exception.Message)
    $exitCode = 1
}
finally {
    Stop-Transcript | Out-Null
}
exit $exitCode
