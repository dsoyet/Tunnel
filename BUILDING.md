# Build and release

Build on Windows with PowerShell 7 and pinned Inno Setup **6.4.3**. Runtime uses Windows PowerShell 5.1, Windows Script Host and Task Scheduler. Build tools are installed per user into `tools/inno` and verified using a GitHub SHA256 digest or valid Jordan Russell Authenticode signature.

CI additionally registers the official App Installer and its official framework dependencies with `Get-WingetTool.ps1 -Register`. Omitting `-Register` only extracts binaries for manifest validation. End-user installations do not install these build/test tools. See `docs/VERIFICATION.md` for the current Winget acceptance blocker; failed acceptance prevents formal publication.

```powershell
$iscc = .\scripts\Get-BuildTools.ps1
.\scripts\Build.ps1 -Iscc $iscc
.\scripts\Build.ps1 -Version v0.0.22 -Revision 2 -Iscc $iscc
winget validate --manifest .\dist\Share.OpenAITunnel.yaml
```

`Get-Upstream.ps1` runs independently. It selects official full-client Windows ZIP assets dynamically, rejects drafts/prereleases, verifies GitHub SHA256 asset digests, and extracts every package file. Missing trusted verification information, ambiguous assets or an unrecognized layout fail the build. No self-computed hash is represented as official verification. Downloads occur at build time, never during end-user installation.

`dist` contains both architecture installers when upstream supplies ARM64, SHA256SUMS.txt, a singleton Winget manifest, upstream-sources.json and release-info.json. Published metadata excludes local staging paths. PackageVersion and Windows Installed Apps DisplayVersion use the same four-component version. AppId remains fixed across architectures and independent from Syncthing.

The workflow checks daily at 02:23 UTC (10:23 Asia/Shanghai) and on manual dispatch. Push/PR runs build and test without publishing. Daily/manual checks skip existing release tags. Tests and manifest validation precede a separate contents-write publishing job, which uploads a draft then publishes. Failed drafts remain for inspection, never silently replaced. Only GITHUB_TOKEN is used. No Winget source or winget-pkgs PR is created. GitHub may disable fork schedules after inactivity; verify Actions and the scheduled workflow remain enabled on the default branch.

Use `tests/Smoke.ps1 -Distribution ./dist` only on a disposable Windows account/VM. It refuses an existing production install. See TESTING.md for exact coverage and remaining interactive acceptance requirements. Increase packaging.json revision before repairing a published upstream version. Unsupported upstream version formats or changed archive structures stop for review.
