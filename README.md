# EIS (Muzo JASU) – Intune Win32 deployment

Deploys the Muzo JASU EIS application with Microsoft Intune as **two Win32 apps**:

| Package | Contents | Purpose | Install behavior | Depends on |
|---|---|---|---|---|
| **EIS Runtime** | `EIS-Runtime.msi`, `app.ini` | Per-user MSI install + `app.ini` copied to the EIS program folder | **User** (the MSI cannot run as System) | – |
| **EIS Service** | `Service\` folder (`MuzoJasuEisWindowsService.exe` + files), optional `app.ini` | Copies binaries to `C:\Muzo\Service`, registers and starts the service; copies `app.ini` to Program Files if EIS is installed there | System | – (assigned separately) |

Logs:

- **EIS Service** (System) writes to `C:\ProgramData\Microsoft\IntuneManagementExtension\Logs` – included in Intune **Collect diagnostics**.
- **EIS Runtime** (User) writes to `%LOCALAPPDATA%\EIS-Intune\Logs` of the signed-in user – a standard user cannot write to the IME Logs folder. These logs are **not** included in Collect diagnostics.

> Test on a pilot device before production rollout.

## Repository layout

```
README.md            deployment guide
TROUBLESHOOTING.md   logs, errors, updates
scripts/
├── EIS-Runtime/   Install-EISRuntime.ps1, Uninstall-EISRuntime.ps1, Detect-EISRuntime.ps1
└── EIS-Service/   Install-EISService.ps1, Uninstall-EISService.ps1, Detect-EISService.ps1
```

## Prerequisites

- Intune administrator role (or a custom role that can create and assign apps)
- [Microsoft Win32 Content Prep Tool](https://github.com/microsoft/Microsoft-Win32-Content-Prep-Tool) (`IntuneWinAppUtil.exe`)
- Windows 10 22H2 / Windows 11, 64-bit, enrolled in Intune
- The EIS-Runtime MSI **product code** (from `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall` of the user on a test device – see the quick checks in [TROUBLESHOOTING.md](TROUBLESHOOTING.md))

## 1. Packaging folder layout

Keep the scripts **outside** the `Source` folders – with the *PowerShell script* installer type they are uploaded separately in Intune.

```
C:\Pkg\
├── EIS-Runtime\
│   ├── Source\          EIS-Runtime.msi, app.ini
│   └── Out\
└── EIS-Service\
    ├── Source\          setup.txt (empty placeholder), app.ini (optional, see 4.)
    │   └── Service\     MuzoJasuEisWindowsService.exe + all its files
    └── Out\
```

## 2. Build the .intunewin packages

For EIS Service, point `-s` at a file that is **not** an MSI so *Install behavior* can be set to System. For EIS Runtime the setup file does not matter: the MSI is per-user and the app must run as **User** anyway.

```
IntuneWinAppUtil.exe -c C:\Pkg\EIS-Runtime\Source -s app.ini   -o C:\Pkg\EIS-Runtime\Out
IntuneWinAppUtil.exe -c C:\Pkg\EIS-Service\Source -s setup.txt -o C:\Pkg\EIS-Service\Out
```

## 3. Intune app configuration

**Apps > Windows > Create > Windows app (Win32)**

> **Portal quirk:** on a new app the *Installer type* dropdown stays greyed out until you type something (e.g. `x`) into *Install command* / *Uninstall command*. Then switch it to **PowerShell script**. If Multi-Admin Approval is enabled, scripts can only be added after the app is created (Properties > Program > Edit).

| Setting | EIS Runtime | EIS Service |
|---|---|---|
| Installer type | PowerShell script → `Install-EISRuntime.ps1` | PowerShell script → `Install-EISService.ps1` |
| Uninstaller type | PowerShell script → `Uninstall-EISRuntime.ps1` | PowerShell script → `Uninstall-EISService.ps1` |
| Run script as 32-bit process | No | No |
| Enforce signature check | No (Yes if signed) | No (Yes if signed) |
| Install behavior | **User** | **System** |
| Device restart behavior | Determine behavior based on return codes | Same |
| Return codes | 0 Success, 1707 Success, 3010 Soft reboot, 1641 Hard reboot, 1618 Retry | Same |
| Requirements | 64-bit, Windows 10 22H2 / Windows 11 | Same |
| Detection | Custom script → `Detect-EISRuntime.ps1` (32-bit: No; runs as the user) | Custom script → `Detect-EISService.ps1` (32-bit: No) |
| Dependencies | – | – (no cross-context dependency on the User app) |
| Assignment | **Required → user group** (user must be signed in) | **Required → device group** |

Before uploading, set the product code in `Detect-EISRuntime.ps1` (required) and `Uninstall-EISRuntime.ps1` (optional – without it the script looks the product up by name).

## 4. What the install scripts do

### EIS Runtime – `Install-EISRuntime.ps1` (User context)

1. Starts a transcript in `%LOCALAPPDATA%\EIS-Intune\Logs` (never fails the install if logging is not possible) and logs the package folder content.
2. Checks that `EIS-Runtime.msi` and `app.ini` are in the package.
3. Stops the user's `EIS` process.
4. Installs the MSI per-user: `msiexec /i EIS-Runtime.msi /qn /norestart /l*v EIS-Runtime-msi.log` (no `ALLUSERS`).
5. Finds the EIS folder (`%LOCALAPPDATA%\Programs\EIS`, `%LOCALAPPDATA%\EIS`, Program Files, or `InstallLocation` in HKCU Uninstall) and copies `app.ini` there. If the user cannot write to it (Program Files), it logs a warning – the EIS Service package copies `app.ini` instead.
6. Exit codes:

| Code | Meaning |
|---|---|
| 0 | Success |
| 3010 | Success, reboot required (MSI 3010/1641) |
| 1618 | Another installation in progress – Intune retries |
| 2 | `EIS-Runtime.msi` not found in the package |
| 3 | `app.ini` not found in the package |
| 4 | EIS program folder not found after install |
| other (e.g. 1603) | MSI error – see `EIS-Runtime-msi.log` |
| 1 | Any other error – see `EIS-Runtime-Install.log` |

**Detection** (`Detect-EISRuntime.ps1`): Windows Installer `ProductState` of the product code = 5 (installed for the current user or the machine).

**Uninstall** (`Uninstall-EISRuntime.ps1`): `msiexec /x {product code} /qn` (product code looked up by name in HKCU/HKLM if not set); exit 1605 (not installed) is treated as success.

> **Check with the vendor:** the EIS service runs as SYSTEM. A per-user runtime is only installed for the signed-in user – confirm the service works with it, or ask for a per-machine MSI.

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
7. If `app.ini` is in the package and EIS is installed under Program Files, copies `app.ini` there (the user-context Runtime install cannot write to Program Files).
8. Starts the service and waits up to 60 s for status **Running**; otherwise exits 1.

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

`C:\Pkg\scripts` stands for wherever you keep the scripts from this repository. Exit code 0 = success.

Test **EIS Runtime** as the signed-in standard user instead (normal, non-elevated PowerShell in `C:\Pkg\EIS-Runtime\Source`), then check `%LOCALAPPDATA%\EIS-Intune\Logs`.

## 5. Rollout

1. Remove the assignments of the old combined EIS app (keep the app until the pilot passes).
2. Assign **EIS Runtime** as Required to a pilot **user** group and **EIS Service** as Required to the pilot users' **device** group.
3. Devices where an earlier deployment registered the service with a broken path are repaired automatically.
4. Confirm both apps report *Installed* for all pilot devices.
5. Extend to production groups, then delete the old app.

## 6. Troubleshooting and updates

Log locations, common errors, quick checks and update procedure: see [TROUBLESHOOTING.md](TROUBLESHOOTING.md).
