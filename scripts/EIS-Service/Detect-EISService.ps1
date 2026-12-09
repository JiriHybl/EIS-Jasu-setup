$ServiceName     = 'MuzoJasuEisWindowsService'
$ServiceExe      = 'C:\Muzo\Service\MuzoJasuEisWindowsService.exe'
$ExpectedVersion = ''   # optional, e.g. '2.4.1.0' - forces update when a new version is packaged

$svc = Get-CimInstance Win32_Service -Filter ("Name='{0}'" -f $ServiceName) -ErrorAction SilentlyContinue
if (-not $svc -or -not (Test-Path $ServiceExe)) { exit 1 }
if ($svc.PathName.Trim('"') -ne $ServiceExe) { exit 1 }
if ($ExpectedVersion -and ((Get-Item $ServiceExe).VersionInfo.FileVersion -ne $ExpectedVersion)) { exit 1 }

Write-Output 'EIS Service detected'
exit 0
