Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
function Get-GitHubJson([string]$Uri) {
    $headers = @{ Accept = 'application/vnd.github+json'; 'User-Agent' = 'OpenAITunnel-Installer' }
    if ($env:GITHUB_TOKEN) { $headers.Authorization = "Bearer $env:GITHUB_TOKEN" }
    Invoke-RestMethod -Uri $Uri -Headers $headers
}
function Get-UpstreamRelease([string]$Version) {
    $endpoint = 'latest'
    if ($Version) { $endpoint = 'tags/' + [uri]::EscapeDataString($Version) }
    $release = Get-GitHubJson "https://api.github.com/repos/openai/tunnel-client/releases/$endpoint"
    if ($release.draft -or $release.prerelease) { throw 'Only stable official releases are supported.' }
    if ($release.tag_name -notmatch '^v?(\d+)\.(\d+)\.(\d+)$') { throw 'Unsupported upstream version; review version mapping before packaging.' }
    $release
}
function Get-PackageVersion([string]$Tag, [int]$Revision) {
    if ($Tag -notmatch '^v?(\d+)\.(\d+)\.(\d+)$' -or $Revision -lt 1 -or $Revision -gt 65535) { throw 'Invalid package version.' }
    foreach ($part in @($Matches[1], $Matches[2], $Matches[3])) { if ([long]$part -gt 65535) { throw 'Version component exceeds Windows limit.' } }
    "$($Matches[1]).$($Matches[2]).$($Matches[3]).$Revision"
}
function Get-WindowsAssets($Release) {
    # Match the full client flavor and platform, never pin the versioned filename.
    $result = @()
    foreach ($arch in @('x64','arm64')) {
        $cpu = if ($arch -eq 'x64') { '(amd64|x86_64|x64)' } else { 'arm64|aarch64' }
        $items = @($Release.assets | Where-Object { $_.name -match "^tunnel-client-(?!runtime).*windows[-_]($cpu)\.zip$" })
        if ($items.Count -gt 1) { throw "Ambiguous full-client assets for $arch" }
        if ($items.Count -eq 1) { $result += [pscustomobject]@{ Architecture = $arch; Asset = $items[0] } }
    }
    if (-not @($result | Where-Object Architecture -eq 'x64').Count) { throw 'No Windows x64 full-client archive found.' }
    $result
}
function Save-VerifiedAsset($Asset, [string]$Destination) {
    if ($Asset.browser_download_url -notmatch '^https://github\.com/openai/tunnel-client/releases/download/') { throw 'Unexpected upstream asset origin.' }
    if (-not $Asset.digest -or $Asset.digest -notmatch '^sha256:([a-fA-F0-9]{64})$') {
        throw "No trusted GitHub SHA256 digest for $($Asset.name). Refusing an unverified build."
    }
    $expected = $Matches[1]
    Invoke-WebRequest -Uri $Asset.browser_download_url -OutFile $Destination
    $actual = (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash
    if ($actual -ne $expected) { throw "Official asset digest mismatch: $($Asset.name)" }
    $actual.ToLowerInvariant()
}
