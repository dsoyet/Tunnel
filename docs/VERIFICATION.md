# Phase 1 verification — 2026-12-05

Status: **test candidate; not fully accepted; no formal GitHub Release**.

Source is hosted in the existing dsoyet/Tunnel repository. Repository visibility was not changed. No real account credentials, user Profiles or runtime logs were committed. No Winget community PR or custom Winget source was created.

## Build

- Official upstream: `v0.0.22`; package version: `0.0.22.1`.
- Windows x64 and ARM64 full archives were checked against the official GitHub Release Asset SHA256 digests. Full archive contents, companion binaries, LICENSE and NOTICE are retained.
- Inno Setup 6.4.3 compiled both installers. Both architecture-specific Singleton Manifests pass `winget validate` with schema 1.28.0.
- Local candidate outputs are in `dist/candidate/`, excluded from Git. They include installers, SHA256SUMS.txt, manifests, release-info.json and upstream-sources.json. The final local candidate was rebuilt from complete cached official archives after rechecking their SHA256 against the captured official release digests; a fresh network ARM64 download had stalled.

## Passed

| Verification | Evidence / scope |
| --- | --- |
| Ordinary-user silent EXE installation | Windows 11 x64, build 26200; Inno log reports `User privileges: None`, HKCU installation |
| Installed version and overwrite upgrade | Registry version matches package version; Profile path and autostart setting preserved |
| Chinese/space paths | UTF-8 Profile path survives PowerShell 7 and Windows PowerShell 5.1; valid Profile filename in a Chinese/space directory runs |
| Real interactive task execution | Session 1; official client plus local official MCP stub, synthetic key and loopback control-plane endpoint; no OpenAI credentials |
| Start / duplicate suppression / Restart | Exactly one managed client; Restart replaces its process |
| Failure retry | Force-ending the managed client results in a replacement after the configured delay |
| Manual Stop | No restart during a subsequent observation longer than one minute |
| Running overwrite upgrade | Managed instance stopped before replacement, restored afterwards; Profile bytes unchanged |
| Job ownership | Synthetic parent and child both terminate on managed Stop; process is assigned suspended before any child can escape |
| Bounded logs | Continuous output rotates within four 5 MiB files |
| Updater validation | Mock transport/registry/Winget checks cover check-only, install/upgrade delegation, tamper/digest rejection and temporary cleanup |
| Silent EXE uninstall | Task and Installed Apps registration removed; settings preserved by uninstaller; test-only settings subsequently cleaned up |
| Isolation from another install | An independent portable Tunnel instance remained running throughout installation, lifecycle, upgrade and uninstall tests |

CI also passed build, manifest validation, process/log tests and updater tests. An earlier CI run passed the complete direct-EXE and interactive-task suite, including running upgrade. Latest runs execute Winget first and correctly block later publishing when that acceptance test fails.

## Blocking Winget acceptance

[Latest acceptance attempt](https://github.com/dsoyet/Tunnel/actions/runs/47483185258): official registered App Installer, local manifest policy enabled on the disposable runner, loopback test installer download and SHA256 verification succeed. WinGet then remains at **Starting package install**. The Inno installer log is never created. The acceptance timeout fails the build and the publishing job is skipped.

This reproduces with both the runner context and a current-user interactive task. The runner uses the built-in Administrator account, which can remain elevated even when a task requests RunLevel 0; it must not be represented as an ordinary-user test.

[WinGet issue 6506](https://github.com/microsoft/winget-cli/issues/6506) reports similar pre-process-launch symptoms. It is **not proof of the root cause here**. No Windows protection was disabled on the user's machine, no fake successful result was substituted, and no formal release was published.

Consequently, **actual Winget install/upgrade/uninstall and the updater's live release-to-install path are not marked as passed**. Candidate manifest InstallerUrls point to the eventual versioned release and are unavailable until a release exists. Direct EXE testing is currently the usable installation path.

## Still requires device acceptance

- Actual sign-out/sign-in startup delay and visual confirmation of no console flash.
- Sleep/resume, network recovery and sustained battery operation.
- Windows MCP access to the actual user's desktop and real account connectivity, with credentials entered locally.
- Native ARM64 execution; ARM64 compilation and manifest validation alone do not establish runtime success.
- WinGet end-to-end installation/upgrade/uninstall on a normal Windows 11 desktop after its local manifest policy is enabled, plus live updater checks against a future successful formal release.

Full procedures are in TESTING.md. Windows requires an administrator once to enable `LocalManifestFiles` when disabled; the application EXE itself installs without administrator privileges. No automatic update task is created.
