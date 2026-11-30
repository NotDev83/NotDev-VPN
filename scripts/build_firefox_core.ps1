param(
  [Parameter(Mandatory = $true)]
  [string]$ReleaseDirectory
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

# Pin the upstream source: never build a moving main branch in a release.
$UpstreamCommit = "48228f9277d10067fcc231de68938d838c485694"
$SourceDirectory = Join-Path $env:RUNNER_TEMP "notdev-firefox-vpn-core-$UpstreamCommit"
$ReleaseDirectory = [System.IO.Path]::GetFullPath($ReleaseDirectory)
$Output = Join-Path $ReleaseDirectory "Firefox-VPN-Core.exe"

if (!(Get-Command git -ErrorAction SilentlyContinue)) {
  throw "Git is required to fetch the pinned Firefox VPN core source."
}
if (!(Get-Command go -ErrorAction SilentlyContinue)) {
  throw "Go is required to build the Firefox VPN core."
}

Remove-Item -LiteralPath $SourceDirectory -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $ReleaseDirectory | Out-Null

git clone --filter=blob:none --no-checkout https://github.com/armanlife/arman-vpn-client.git $SourceDirectory
if ($LASTEXITCODE -ne 0) { throw "Could not clone the Firefox VPN core source." }

git -C $SourceDirectory fetch --depth 1 origin $UpstreamCommit
if ($LASTEXITCODE -ne 0) { throw "Could not fetch pinned Firefox VPN core commit $UpstreamCommit." }

git -C $SourceDirectory checkout --detach FETCH_HEAD
if ($LASTEXITCODE -ne 0) { throw "Could not check out the pinned Firefox VPN core source." }

$actualCommit = (git -C $SourceDirectory rev-parse HEAD).Trim()
if ($actualCommit -ne $UpstreamCommit) {
  throw "Firefox VPN core source mismatch. Expected $UpstreamCommit, got $actualCommit."
}

$goModPath = Join-Path $SourceDirectory "core/go.mod"
$goMod = Get-Content -LiteralPath $goModPath -Raw
$goVersion = [regex]::Match($goMod, '(?m)^go\s+(\d+\.\d+(?:\.\d+)?)\s*$')
if (!$goVersion.Success) { throw "Could not read the Go version from the pinned Firefox VPN core go.mod." }

# The upstream module currently requires Go 1.27.2. Let Go select/download
# that exact toolchain rather than silently compiling with the app's older one.
$env:GOTOOLCHAIN = "go$($goVersion.Groups[1].Value)"
$env:GOOS = "windows"
$env:GOARCH = "amd64"
$env:CGO_ENABLED = "0"

Push-Location (Join-Path $SourceDirectory "core")
try {
  go version
  go build -mod=readonly -trimpath -buildvcs=false -ldflags="-s -w" -o $Output ./cmd/arman-vpn-core
  if ($LASTEXITCODE -ne 0) { throw "Firefox VPN core build failed." }
} finally {
  Pop-Location
}

if (!(Test-Path -LiteralPath $Output) -or (Get-Item -LiteralPath $Output).Length -lt 1MB) {
  throw "Firefox VPN core executable is missing or unexpectedly small: $Output"
}

$versionOutput = (& $Output -version 2>&1 | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or !$versionOutput) {
  throw "The built Firefox VPN core failed its version check."
}

$licenseSource = Join-Path $SourceDirectory "LICENSE"
if (!(Test-Path -LiteralPath $licenseSource)) {
  throw "The upstream GPL-3.0 license file is missing."
}
Copy-Item -LiteralPath $licenseSource -Destination (Join-Path $ReleaseDirectory "LICENSE-Firefox-VPN-Core.txt") -Force

Write-Host "Built Firefox VPN core $versionOutput from pinned commit $UpstreamCommit."
Write-Host "Output: $Output"
