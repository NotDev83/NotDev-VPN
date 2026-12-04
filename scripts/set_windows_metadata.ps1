param(
    [string]$ProductName = 'NotDev VPN',
    [string]$ProductVersion = ''
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($ProductVersion)) {
    $versionMatches = @(Select-String -Path "pubspec.yaml" -Pattern '^version:\s*(\d+\.\d+\.\d+)(?:\+\d+)?\s*$')
    if ($versionMatches.Count -ne 1) { throw "Could not resolve one numeric app version from pubspec.yaml." }
    $ProductVersion = $versionMatches[0].Matches[0].Groups[1].Value
}

$baseVersionMatch = [regex]::Match($ProductVersion, '^(\d+\.\d+\.\d+)(?:-ND(\d+))?(?:\s+F)?$')
if (!$baseVersionMatch.Success) {
    throw "ProductVersion must be X.Y.Z, X.Y.Z-NDn, optionally followed by F; got '$ProductVersion'."
}
$versionParts = $baseVersionMatch.Groups[1].Value.Split('.')
$revision = if ($baseVersionMatch.Groups[2].Success) { [int]$baseVersionMatch.Groups[2].Value } else { 0 }
$fixedVersion = "$($versionParts[0]),$($versionParts[1]),$($versionParts[2]),$revision"

$rc = "windows/runner/Runner.rc"
if (!(Test-Path $rc)) { throw "Windows resource file not found: $rc" }
$icon = "windows/runner/resources/app_icon.ico"
if (!(Test-Path $icon)) { throw "NotDev Windows app icon not found: $icon" }

$rcSource = Get-Content $rc -Raw
if ($rcSource -notmatch 'app_icon\.ico') { throw "Windows runner resource file does not reference app_icon.ico." }

# Keep only the requested VERSIONINFO string fields.
$rcSource = [regex]::Replace($rcSource, '(?m)^[ \t]*VALUE "CompanyName".*\r?\n', '')
$rcSource = [regex]::Replace($rcSource, '(?m)^[ \t]*VALUE "FileDescription".*\r?\n', '')
$rcSource = [regex]::Replace($rcSource, '(?m)^[ \t]*VALUE "FileVersion".*\r?\n', '')
$rcSource = [regex]::Replace($rcSource, '(?m)^[ \t]*VALUE "Comments".*\r?\n', '')
$rcSource = [regex]::Replace($rcSource, '(?m)^[ \t]*VALUE "ProductName".*$', { param($match) ('            VALUE "ProductName", "' + $ProductName + '\0"') })
$rcSource = [regex]::Replace($rcSource, '(?m)^[ \t]*VALUE "ProductVersion".*$', { param($match) ('            VALUE "ProductVersion", "' + $ProductVersion + '\0"') })

$lines = $rcSource -split "\r?\n"
$updatedLines = [System.Collections.Generic.List[string]]::new()
$companyInserted = $false
foreach ($line in $lines) {
    $updatedLines.Add($line)
    if ($line -match '^[ \t]*VALUE "ProductVersion"') {
        $updatedLines.Add('            VALUE "CompanyName", "NotDev\0"')
        $companyInserted = $true
    }
}
if (!$companyInserted) { throw "ProductVersion resource entry is missing; cannot insert CompanyName." }
$rcSource = $updatedLines -join [Environment]::NewLine

# Keep both fixed Windows version fields numeric and align the fourth component with ND.
$rcSource = [regex]::Replace($rcSource, '(?m)^[ \t]*FILEVERSION[ \t]+.*$', " FILEVERSION $fixedVersion")
$rcSource = [regex]::Replace($rcSource, '(?m)^[ \t]*PRODUCTVERSION[ \t]+.*$', " PRODUCTVERSION $fixedVersion")

$expectedProductName = 'VALUE "ProductName", "' + $ProductName + '\0"'
$expectedProductVersion = 'VALUE "ProductVersion", "' + $ProductVersion + '\0"'
if ($rcSource -match 'VALUE "FileDescription"|VALUE "FileVersion"|VALUE "Comments"' -or
    !$rcSource.Contains($expectedProductName) -or
    !$rcSource.Contains($expectedProductVersion) -or
    !$rcSource.Contains('VALUE "CompanyName", "NotDev\0"') -or
    $rcSource -notmatch "(?m)^[ \t]*FILEVERSION $([regex]::Escape($fixedVersion))$" -or
    $rcSource -notmatch "(?m)^[ \t]*PRODUCTVERSION $([regex]::Escape($fixedVersion))$") {
    throw "Windows VERSIONINFO metadata did not match the requested product fields."
}

[System.IO.File]::WriteAllText($rc, $rcSource, [System.Text.UTF8Encoding]::new($false))
$written = Get-Content $rc -Raw
if (!$written.Contains($expectedProductName) -or
    !$written.Contains($expectedProductVersion) -or
    !$written.Contains('VALUE "CompanyName", "NotDev\0"') -or
    $written -notmatch "(?m)^[ \t]*FILEVERSION $([regex]::Escape($fixedVersion))$" -or
    $written -notmatch "(?m)^[ \t]*PRODUCTVERSION $([regex]::Escape($fixedVersion))$") {
    throw "Windows VERSIONINFO metadata was not written exactly as requested."
}
Write-Host "Configured Runner.rc: CompanyName=NotDev, ProductName=$ProductName, ProductVersion=$ProductVersion; FileVersion string is absent; fixed FileVersion and ProductVersion=$fixedVersion."
