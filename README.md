# EIS (Muzo JASU) – Intune Win32 deployment

Deploys the Muzo JASU EIS application with Microsoft Intune as **two Win32 apps**:

| Package | Contents | Purpose | Install behavior | Depends on |
|---|---|---|---|---|
| **EIS Runtime** | `EIS-Runtime.msi`, `app.ini` | Per-machine MSI install + `app.ini` copied to the EIS program folder | System | – |
| **EIS Service** | `Service\` folder (`MuzoJasuEisWindowsService.exe` + files) | Copies binaries to `C:\Muzo\Service`, registers and starts the service | System | EIS Runtime (auto-install) |

All scripts write a transcript to `C:\ProgramData\Microsoft\IntuneManagementExtension\Logs`, so the logs are included in the Intune **Collect diagnostics** output.

> Test on a pilot device before production rollout.

## Repository layout

```
scripts/
├── EIS-Runtime/   Install-EISRuntime.ps1, Uninstall-EISRuntime.ps1, Detect-EISRuntime.ps1
└── EIS-Service/   Install-EISService.ps1, Uninstall-EISService.ps1, Detect-EISService.ps1
```

## Prerequisites

- Intune administrator role (or a custom role that can create and assign apps)
- [Microsoft Win32 Content Prep Tool](https://github.com/microsoft/Microsoft-Win32-Content-Prep-Tool) (`IntuneWinAppUtil.exe`)
- Windows 10 22H2 / Windows 11, 64-bit, enrolled in Intune
- The EIS-Runtime MSI **product code** (from `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall` on a test device)

## 1. Packaging folder layout

Keep the scripts **outside** the `Source` folders – with the *PowerShell script* installer type they are uploaded separately in Intune.

```
C:\Pkg\
├── EIS-Runtime\
│   ├── Source\          EIS-Runtime.msi, app.ini
│   └── Out\
└── EIS-Service\
    ├── Source\          setup.txt (empty placeholder)
    │   └── Service\     MuzoJasuEisWindowsService.exe + all its files
    └── Out\
```

## 2. Build the .intunewin packages

Point `-s` at a file that is **not** the MSI. If the MSI is the setup file, Intune reads its install context and locks *Install behavior* (System/User is greyed out) unless the MSI is dual-mode.

```
IntuneWinAppUtil.exe -c C:\Pkg\EIS-Runtime\Source -s app.ini   -o C:\Pkg\EIS-Runtime\Out
IntuneWinAppUtil.exe -c C:\Pkg\EIS-Service\Source -s setup.txt -o C:\Pkg\EIS-Service\Out
```

## 3. Intune app configuration

**Apps > Windows > Create > Windows app (Win32)**

| Setting | EIS Runtime | EIS Service |
|---|---|---|
| Installer type | PowerShell script → `Install-EISRuntime.ps1` | PowerShell script → `Install-EISService.ps1` |
| Uninstaller type | PowerShell script → `Uninstall-EISRuntime.ps1` | PowerShell script → `Uninstall-EISService.ps1` |
| Run script as 32-bit process | No | No |
| Enforce signature check | No (Yes if signed) | No (Yes if signed) |
| Install behavior | **System** | **System** |
| Device restart behavior | Determine behavior based on return codes | Same |
| Return codes | 0 Success, 1707 Success, 3010 Soft reboot, 1641 Hard reboot, 1618 Retry | Same |
| Requirements | 64-bit, Windows 10 22H2 / Windows 11 | Same |
| Detection | Custom script → `Detect-EISRuntime.ps1` (32-bit: No) | Custom script → `Detect-EISService.ps1` (32-bit: No) |
| Dependencies | – | **EIS Runtime**, Automatically install = Yes |
| Assignment | Required → device group (optional) | **Required → device group** |

Before uploading, set the product code in `Detect-EISRuntime.ps1` (and optionally in `Uninstall-EISRuntime.ps1`).

## 4. What the install scripts do

### EIS Runtime – `Install-EISRuntime.ps1`

1. Stops the `EIS` process and, if present, the `MuzoJasuEisWindowsService` service (upgrade scenario).
2. Installs `EIS-Runtime.msi` per-machine: `msiexec /i EIS-Runtime.msi ALLUSERS=1 /qn /norestart /l*v EIS-Runtime-msi.log`.
3. Copies `app.ini` to the EIS program folder (`C:\Program Files (x86)\EIS` or `C:\Program Files\EIS`).
4. Restarts the service if it was running before.
5. Exits 0 on success, 3010 when the MSI needs a reboot (3010/1641), 1618 when another installation is running (Intune retries), otherwise 1.

### EIS Service – `Install-EISService.ps1`

1. Stops `MuzoJasuEisWindowsService` if it is already running (update scenario).
2. Creates `C:\Muzo\Service` and copies the content of the package `Service\` folder there (robocopy; exit code 8+ = failure).
3. Checks that `C:\Muzo\Service\MuzoJasuEisWindowsService.exe` exists.
4. Registers the service if it does not exist:
   - Name `MuzoJasuEisWindowsService`, display name *Muzo JASU EIS Windows Service*
   - Binary path `"C:\Muzo\Service\MuzoJasuEisWindowsService.exe"`
   - Startup type **Automatic**, runs as **LocalSystem**
5. If the service already exists with a different path (e.g. a broken path from the old combined app), corrects its `ImagePath`.
6. Sets recovery options: restart after 60 s on the 1st, 2nd and later failures, reset the failure counter after 1 day.
7. Starts the service and waits up to 60 s for status **Running**; otherwise exits 1.

Equivalent manual commands (for reference or a quick test on one device, elevated PowerShell):

```powershell
New-Item -ItemType Directory -Path C:\Muzo\Service -Force | Out-Null
robocopy .\Service C:\Muzo\Service /E
New-Service -Name MuzoJasuEisWindowsService -DisplayName 'Muzo JASU EIS Windows Service' -BinaryPathName '"C:\Muzo\Service\MuzoJasuEisWindowsService.exe"' -StartupType Automatic
sc.exe failure MuzoJasuEisWindowsService reset= 86400 actions= restart/60000/restart/60000/restart/60000
Start-Service MuzoJasuEisWindowsService
```

**Uninstall** (`Uninstall-EISService.ps1`): stops the service, deletes it (`sc.exe delete`), removes `C:\Muzo\Service` and removes `C:\Muzo` if empty.

**Detection** (`Detect-EISService.ps1`): the service exists, its binary path is `C:\Muzo\Service\MuzoJasuEisWindowsService.exe` and the file exists; optionally the file version equals `$ExpectedVersion`.

### Test the scripts as SYSTEM before uploading

Intune runs the scripts as SYSTEM in the extracted package folder. To reproduce this on a test device, use [PsExec](https://learn.microsoft.com/sysinternals/downloads/psexec):

```
psexec -s -i cmd.exe
rem In the new SYSTEM console:
cd /d C:\Pkg\EIS-Service\Source
powershell.exe -ExecutionPolicy Bypass -File C:\Pkg\scripts\EIS-Service\Install-EISService.ps1
echo %ERRORLEVEL%
```

`C:\Pkg\scripts` stands for wherever you keep the scripts from this repository. Exit code 0 = success. Install EIS Runtime first (same way, from `C:\Pkg\EIS-Runtime\Source`), then EIS Service.

## 5. Rollout

1. Remove the assignments of the old combined EIS app (keep the app until the pilot passes).
2. Assign **EIS Service** as Required to a pilot device group – the dependency installs EIS Runtime first.
3. Devices where an earlier deployment registered the service with a broken path are repaired automatically.
4. Confirm both apps report *Installed* for all pilot devices.
5. Extend to production groups, then delete the old app.

## 6. Troubleshooting

| Log | What it shows |
|---|---|
| `EIS-Runtime-Install.log` | Runtime script transcript, incl. failing line number |
| `EIS-Runtime-msi.log` | Verbose Windows Installer log |
| `EIS-Service-Install.log` | Service script transcript (copy, registration, start) |
| `EIS-Service-Uninstall.log` | Service uninstall transcript |
| `AppWorkload.log` | Intune agent view: download, detection, exit codes |

| Symptom | Likely cause | Action |
|---|---|---|
| Install behavior greyed out | MSI used as setup file | Rebuild with `app.ini`/`setup.txt` as setup file, create a new app |
| Exit 1, no transcript | Script never started | Check `AppWorkload.log` for the PowerShell error |
| Exit 1, MSI error in transcript | MSI install failed | Read `EIS-Runtime-msi.log`, search `Return value 3` |
| Service fails to start | Runtime missing, wrong path, missing files | Check service path, runtime state, Application event log |
| App *Failed* although files exist | Detection mismatch | Run the detection script as SYSTEM and compare |

Quick checks:

```powershell
Get-Service MuzoJasuEisWindowsService | Format-List Name, Status, StartType
Get-CimInstance Win32_Service -Filter "Name='MuzoJasuEisWindowsService'" | Select-Object PathName, StartName
Test-Path "${env:ProgramFiles(x86)}\EIS\app.ini"
```

## 7. Updates

- **New MSI or app.ini** – update the EIS Runtime content; set `$ExpectedIniHash` in the detection script so changed `app.ini` triggers a reinstall.
- **New service binaries** – rebuild the EIS Service package; set `$ExpectedVersion` in its detection script.
- **Script-only changes** – edit the script directly in the Intune app; no repackaging needed.
