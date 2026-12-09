<# EIS Runtime - Intune Win32 uninstall #>
$ErrorActionPreference = 'Stop'

# ---------- SETTINGS ----------
$ProductCode     = ''                 # e.g. '{12345678-ABCD-...}'; leave empty to look up by name
$DisplayNameLike = 'EIS*Runtime*'     # used only when $ProductCode is empty
$EisProcessNames = @('EIS')
$ServiceName     = 'MuzoJasuEisWindowsService'
$EisDirs         = @("${env:ProgramFiles(x86)}\EIS", "$env:ProgramW6432\EIS")
$LogDir          = "$env:ProgramData\Microsoft\IntuneManagementExtension\Logs"
# ------------------------------

Start-Transcript -Path (Join-Path $LogDir 'EIS-Runtime-Uninstall.log') -Append -Force | Out-Null
$exitCode = 0
try {
    if (-not $ProductCode) {
        $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
        $entry = Get-ItemProperty $keys -ErrorAction SilentlyContinue |
                 Where-Object { $_.DisplayName -like $DisplayNameLike -and $_.PSChildName -match '^\{[0-9A-Fa-f-]{36}\}$' } |
                 Select-Object -First 1
        if (-not $entry) { Write-Output 'EIS Runtime not installed.'; return }
        $ProductCode = $entry.PSChildName
    }
    Write-Output "Product code: $ProductCode"

    Get-Process -Name $EisProcessNames -ErrorAction SilentlyContinue | Stop-Process -Force
    Stop-Service -Name $ServiceName -Force -ErrorAction SilentlyContinue

    $msiLog  = Join-Path $LogDir 'EIS-Runtime-msi-uninstall.log'
    $msiArgs = '/x {0} /qn /norestart /l*v "{1}"' -f $ProductCode, $msiLog
    $p = Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" -ArgumentList $msiArgs -Wait -PassThru
    Write-Output "msiexec exit code: $($p.ExitCode)"
    if ($p.ExitCode -notin 0, 1605, 1614, 1641, 3010) { throw "MSI uninstall failed ($($p.ExitCode))" }
    if ($p.ExitCode -in 1641, 3010) { $exitCode = 3010 }

    foreach ($d in $EisDirs) { Remove-Item (Join-Path $d 'app.ini') -Force -ErrorAction SilentlyContinue }
}
catch {
    Write-Output ('ERROR at line {0}: {1}' -f $_.InvocationInfo.ScriptLineNumber, $_.Exception.Message)
    $exitCode = 1
}
finally {
    Stop-Transcript | Out-Null
}
exit $exitCode
