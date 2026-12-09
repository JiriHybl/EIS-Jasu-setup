# EIS (Muzo JASU) – Troubleshooting and updates

Back to the [deployment guide](README.md).

## Troubleshooting

| Log | What it shows |
|---|---|
| `%LOCALAPPDATA%\EIS-Intune\Logs\EIS-Runtime-Install.log` | Runtime script transcript (user profile), incl. failing step and line |
| `%LOCALAPPDATA%\EIS-Intune\Logs\EIS-Runtime-msi.log` | Verbose Windows Installer log (user profile) |
| `EIS-Service-Install.log` | Service script transcript (copy, registration, start) |
| `EIS-Service-Uninstall.log` | Service uninstall transcript |
| `AppWorkload.log` | Intune agent view: download, detection, exit codes |

| Symptom | Likely cause | Action |
|---|---|---|
| Install behavior greyed out | MSI used as setup file | Expected for EIS Runtime (User). For EIS Service rebuild with `setup.txt` as setup file and create a new app |
| Installer type greyed out | Portal quirk | Type any text into Install command first |
| Exit 1, no transcript | Script never started, or wrong context (User cannot write to the IME Logs folder) | Check `AppWorkload.log` for the PowerShell error and the context; upload the `.ps1` from this repo (not copied from Word) |
| Exit 1, MSI error in transcript | MSI install failed | Read `EIS-Runtime-msi.log`, search `Return value 3` |
| Runtime fails, *access denied* to `Program Files (x86)\EIS` | Old Runtime script copied `app.ini` as the user | Use the current `Install-EISRuntime.ps1` (no `app.ini`); `app.ini` comes from the EIS Service package |
| Service fails to start | Runtime missing, wrong path, missing files | Check service path, runtime state, Application event log |
| App *Failed* although files exist | Detection mismatch | Run the detection script in the app context (Runtime: as the user, Service: as SYSTEM) and compare |

Quick checks:

```powershell
Get-Service MuzoJasuEisWindowsService | Format-List Name, Status, StartType
Get-CimInstance Win32_Service -Filter "Name='MuzoJasuEisWindowsService'" | Select-Object PathName, StartName
Test-Path "${env:ProgramFiles(x86)}\EIS\app.ini"
# Where did the per-user MSI install? (run as the user)
Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' | Where-Object DisplayName -like '*EIS*' | Select-Object DisplayName, PSChildName, InstallLocation
```

## Updates

- **New MSI** – update the EIS Runtime content and the product code in its detection/uninstall scripts (a new MSI version usually means a new product code).
- **New app.ini** – rebuild the EIS Service package (it copies `app.ini`) and redeploy it.
- **New service binaries** – rebuild the EIS Service package; set `$ExpectedVersion` in its detection script.
- **Script-only changes** – edit the script directly in the Intune app; no repackaging needed.
