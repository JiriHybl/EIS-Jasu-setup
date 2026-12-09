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

## 4. Rollout

1. Remove the assignments of the old combined EIS app (keep the app until the pilot passes).
2. Assign **EIS Service** as Required to a pilot device group – the dependency installs EIS Runtime first.
3. Devices where an earlier deployment registered the service with a broken path are repaired automatically.
4. Confirm both apps report *Installed* for all pilot devices.
5. Extend to production groups, then delete the old app.

## 5. Troubleshooting

| Log | What it shows |
|---|---|
| `EIS-Runtime-Install.log` | Runtime script transcript, incl. failing line number |
| `EIS-Runtime-msi.log` | Verbose Windows Installer log |
| `EIS-Service-Install.log` | Service script transcript |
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

## 6. Updates

- **New MSI or app.ini** – update the EIS Runtime content; set `$ExpectedIniHash` in the detection script so changed `app.ini` triggers a reinstall.
- **New service binaries** – rebuild the EIS Service package; set `$ExpectedVersion` in its detection script.
- **Script-only changes** – edit the script directly in the Intune app; no repackaging needed.
