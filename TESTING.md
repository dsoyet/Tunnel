# Verification and acceptance

CI uses no OpenAI account or real credentials. Passing packaging tests does not establish live tunnel connectivity or Windows MCP desktop access.

## Automated checks

The release workflow validates the generated singleton using `winget validate`, then `tests/Smoke.ps1` checks silent current-user installation, registry version, interactive/least-privilege task settings, battery flags, overwrite upgrade, Profile-path and autostart preservation, invalid-Profile startup, stop, and silent uninstall. It preserves logs as diagnostics. This overwrite test exercises the installer upgrade path with the same version; a genuine version transition through Winget is a separate test below. ARM64 packaging is compiled but execution requires an ARM64 host.

`tests/JobRunner.Tests.ps1` also runs a synthetic parent/child process with no credentials, validates that managed stop removes both, and checks continuous log rotation remains within four 5 MiB files. The schema is pinned to the stable 1.28.0 format, validated with the official Winget client; x64 and ARM64 each have a separate Singleton Manifest.

`tests/Updater.Tests.ps1` mocks transport, registry and Winget to test check-only, install/upgrade delegation, canonical-manifest tamper rejection, digest rejection and cleanup. `tests/TaskRuntime.Tests.ps1` uses the official local MCP stub and a loopback control-plane address to test real interactive task execution, duplicate suppression, Restart, failure retry and manual Stop. It explicitly skips execution in Session 0. `tests/Winget.Smoke.ps1` compiles an older baseline revision and serves both installers over loopback to verify real Winget install, newer-version upgrade, list and uninstall without publishing test packages or using account credentials. Its LocalManifestFiles policy change is limited to disposable CI runners.

## Required manual acceptance (not implied to have passed)

- Use a non-administrator Windows 11 account, with Chinese characters/spaces in account, install and Profile paths. Install x64; repeat on native ARM64.
- Install a prior revision with local Winget manifest, run `winget list OpenAI`, upgrade with a newer revision manifest, verify DisplayVersion and uninstall using exact name. Enable LocalManifestFiles once via administrator if required by Windows policy.
- Configure an existing valid official Profile with secure environment-backed credentials; verify `doctor`, Start, Status, Stop and Restart. No Profile must leave client stopped. An invalid Profile must not run the tunnel.
- Start twice and check exactly one managed instance. Run another independently installed Tunnel and confirm managed Stop/upgrade/uninstall never terminates it.
- Enable autostart, sign out/in; verify delay of approximately 15 seconds, no console flash, correct user/session and no elevation. Disable autostart, repeat login and confirm no start.
- Kill the managed tunnel process abnormally; confirm a retry after approximately one minute. Stop through management; confirm no failure retry and a subsequent manual Start succeeds. Confirm enabled autostart still works at next login.
- Configure a child/grandchild MCP process; Stop must remove the entire managed process tree. Repeat after terminating the background PowerShell host and after force-stopping the task.
- Confirm the Windows MCP server reads and operates the current interactive desktop using a harmless authorized action. Confirm session ID equals the desktop session, never Session 0.
- Sleep/resume and disconnect/reconnect the network; confirm upstream recovers. Unplug AC and remain on battery; confirm continuous task execution.
- Keep the client running across upgrade; confirm it stops before file replacement and resumes after successful upgrade. Stop it before upgrade; confirm it remains stopped. Retain original autostart, Profile bytes, user environment, MCP settings and credentials.
- Interrupt an upgrade; inspect installer logs, reinstall the same package, confirm recovery instructions work and configuration is preserved.
- Generate more than 20 MiB stdout/stderr and confirm bounded rotating files. Check disk-full/log-write error behavior. Do not enable raw HTTP logging.
- Check updater `-CheckOnly`, already-current, install, upgrade, failed download, digest mismatch, wrong manifest version/origin and Winget policy failures. Confirm temporary directory cleanup and no downgrade.
- Dispatch release workflow with an explicit stable upstream tag; verify x64/ARM64 assets, hashes, metadata and manifest. Dispatch again and verify skip. Trigger a build/test failure and confirm no formal release. Verify daily schedule enabled in repository Actions.
- Uninstall while running; confirm task, owned PATH entry, shortcuts, binaries and Installed Apps entry disappear, while external Profile, credentials and logs remain. Verify remote tunnel unchanged.

Record date, Windows build, architecture, package versions, tester and actual result for each item. Live account tests require the device owner's local credentials, which must never enter CI or Git.
