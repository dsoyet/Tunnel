# OpenAI Tunnel for Windows

Lightweight current-user Inno Setup packaging of the **unmodified official OpenAI Tunnel Client**. This is a community installer published by Share, not an OpenAI product distribution channel.

**Phase 1 candidate status (2026-12-05):** x64/ARM64 installers build and their manifests validate. Direct EXE installation and runtime lifecycle checks pass. End-to-end Winget installation is currently blocked in CI before the installer process starts, so **no formal release has been published**. Release download URLs in candidate manifests are not live yet. Use the candidate EXE for testing; see [verification results and remaining acceptance work](docs/VERIFICATION.md).

Windows 11 x64 and ARM64; no administrator account, service, firewall rule, additional user, tray app, or AI runtime is required. Program files go to `%LOCALAPPDATA%\Programs\OpenAITunnel`. The official archive's full contents, cloudflared companion and licenses are included. The `client` subdirectory is added to the current user's PATH; open a new terminal to use it.

## Install

Download the installer matching your CPU from [Releases](https://github.com/dsoyet/Tunnel/releases), or download that release's `Share.OpenAITunnel.yaml` and run:

```powershell
winget install --manifest .\Share.OpenAITunnel.yaml
winget upgrade --manifest .\Share.OpenAITunnel.yaml
winget list OpenAI
winget uninstall --name "OpenAI Tunnel" --exact
```

ARM64 uses `Share.OpenAITunnel.arm64.yaml` in the same commands. Each Singleton Manifest contains one architecture, as required by the Winget schema. The updater selects the native architecture automatically.

Winget local manifests require `LocalManifestFiles` to be enabled. On a machine where it is disabled, Windows requires an administrator to run `winget settings --enable LocalManifestFiles` once. This Windows policy requirement cannot be bypassed by a user installer; running the EXE directly needs no elevation. Local manifest installation does **not** enroll the application in a remote Winget source.

Silent EXE installation: `OpenAITunnel-0.0.22.1-x64-setup.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-`. Silent uninstall: `& "$env:LOCALAPPDATA\Programs\OpenAITunnel\unins000.exe" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART`.

## Configure one Profile

Use the official CLI to create or validate a Profile; existing MCP servers and credentials remain under your control. This installer never creates a tunnel or changes a workspace. Follow the [official configuration reference](https://github.com/openai/tunnel-client/blob/master/docs/configuration.md) and [onboarding guide](https://github.com/openai/tunnel-client/blob/master/docs/onboarding.md).

```powershell
$manage = "$env:LOCALAPPDATA\Programs\OpenAITunnel\runtime\Manage-OpenAITunnel.ps1"
& $manage -Action SetProfile -ProfilePath 'C:\Users\你的名字\Tunnel 配置\profile.yaml'
& $manage -Action EnableAutostart
& $manage -Action Start
& $manage -Action Status
```

Only the absolute Profile **path** is stored in `%LOCALAPPDATA%\OpenAITunnel\settings.json`. No Profile contents are copied or uploaded. Missing or locally invalid Profiles do not launch `run`. Official `doctor` validates before launch; use `tunnel-client doctor --profile-file '<path>'` yourself for details. A running task indicates a process, not a healthy OpenAI connection.

The upstream client validates the Profile filename stem: use a filename such as `profile.yaml` (letters, digits, `.`, `_`, `-`). Parent directories may contain Chinese characters and spaces. This is an upstream naming rule; the installer does not rename or rewrite Profiles.

Upstream supports explicit `--profile-file`; named profiles otherwise resolve using `--profile-dir`, `TUNNEL_CLIENT_PROFILE_DIR`, `$XDG_CONFIG_HOME/tunnel-client`, then `~/.config/tunnel-client`. This installer uses explicit paths. Use official `env:VARIABLE_NAME` references in YAML and configure required user environment variables securely outside command arguments. New launches refresh persisted user environment variables. Conflicting profile-selection environment variables are removed only from the managed child environment; other official environment settings are inherited. Relative MCP paths resolve from the Profile's directory.

Available actions: `Start`, `Stop`, `Restart`, `Status`, `EnableAutostart`, `DisableAutostart`, `ViewLogs`, `SetProfile`. Start menu shortcuts provide common actions. Autostart is opt-in after Profile configuration. `Stop` cancels failure retries; `Start` resumes manually. Disable autostart to prevent future login launches.

The `OpenAI Tunnel` task uses the current user's interactive token and least privilege, with a 15-second logon delay, no runtime limit, battery execution, duplicate suppression and one-minute failure retries (up to 999 attempts). A synchronous hidden Windows Script Host starts PowerShell without a console. Windows Job Objects contain Tunnel and its child processes. No Session 0 service is involved. A different task with the same name is refused, never overwritten.

The hidden task host retries a failed client after one minute, with an interruptible delay so Stop cancels it immediately. Task Scheduler additionally retries a failed host up to 999 times. The host exits with the managed task; no separate management service is installed. Status distinguishes a client retry delay from a running client.

Logs use official stdout/stderr output, captured to `%LOCALAPPDATA%\OpenAITunnel\tunnel.log` with three 5 MiB backups (about 20 MiB maximum). Raw HTTP logging is explicitly disabled. Profile-selected file logging is overridden for bounded capture. Treat logs and user configuration as private; never upload them without review.

## Updates and removal

```powershell
& "$env:LOCALAPPDATA\Programs\OpenAITunnel\Update-OpenAITunnel.ps1" -CheckOnly
& "$env:LOCALAPPDATA\Programs\OpenAITunnel\Update-OpenAITunnel.ps1"
```

The updater checks this repository's latest stable release, verifies the release manifest digest, identity, version and installer origin, then delegates installation to Winget. No update task is created. It removes its temporary download directory. A new upstream `0.0.23` maps to `0.0.23.1`; a packaging fix of `0.0.22` maps to `0.0.22.2`. Published assets are never replaced.

Upgrades stop only the managed instance, preserve Profile and autostart settings, and restore a previously running task. On an interrupted upgrade, re-run the same installer; the retained `upgrade-state.json` records whether runtime restoration is needed. If necessary reinstall the last known good EXE, then run `Start`. Uninstall removes the task, owned PATH entry, shortcuts and program files, while preserving `%LOCALAPPDATA%\OpenAITunnel`, external Profiles, credentials and logs. It never removes remote tunnels.

See [BUILDING.md](BUILDING.md), [TESTING.md](TESTING.md), [migration analysis](docs/MIGRATION.md), and [third-party notices](THIRD-PARTY-NOTICES.md).
