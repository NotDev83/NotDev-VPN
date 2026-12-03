param(
    [string]$ProductName = 'NotDev VPN',
    [string]$ProductVersion = ''
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($ProductVersion)) {
    $pubspecVersion = Select-String -Path "pubspec.yaml" -Pattern '^version:\s*(\d+\.\d+\.\d+)(?:\+\d+)?\s*$versionParts = $ProductVersion.Split('.')
if ($versionParts.Count -ne 3 -or ($versionParts | Where-Object { $_ -notmatch '^\d+$' })) {
    throw "ProductVersion must be a numeric X.Y.Z value; got '$ProductVersion'."
}
$fixedProductVersion = "$($versionParts[0]),$($versionParts[1]),$($versionParts[2]),0"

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

# Keep the file version numeric resource at 0.0.0.0; ProductVersion follows X.Y.Z.
$rcSource = [regex]::Replace($rcSource, '(?m)^[ \t]*FILEVERSION[ \t]+.*$', ' FILEVERSION 0,0,0,0')
$rcSource = [regex]::Replace($rcSource, '(?m)^[ \t]*PRODUCTVERSION[ \t]+.*$', " PRODUCTVERSION $fixedProductVersion")

$expectedProductName = 'VALUE "ProductName", "' + $ProductName + '\0"'
$expectedProductVersion = 'VALUE "ProductVersion", "' + $ProductVersion + '\0"'
if ($rcSource -match 'VALUE "FileDescription"|VALUE "FileVersion"|VALUE "Comments"' -or
    !$rcSource.Contains($expectedProductName) -or
    !$rcSource.Contains($expectedProductVersion) -or
    !$rcSource.Contains('VALUE "CompanyName", "NotDev\0"') -or
    $rcSource -notmatch '(?m)^[ \t]*FILEVERSION 0,0,0,0$' -or
    $rcSource -notmatch "(?m)^[ \t]*PRODUCTVERSION $([regex]::Escape($fixedProductVersion))$") {
    throw "Windows VERSIONINFO metadata did not match the requested product fields."
}

[System.IO.File]::WriteAllText($rc, $rcSource, [System.Text.UTF8Encoding]::new($false))
$written = Get-Content $rc -Raw
if (!$written.Contains($expectedProductName) -or
    !$written.Contains($expectedProductVersion) -or
    !$written.Contains('VALUE "CompanyName", "NotDev\0"') -or
    $written -notmatch '(?m)^[ \t]*FILEVERSION 0,0,0,0$' -or
    $written -notmatch "(?m)^[ \t]*PRODUCTVERSION $([regex]::Escape($fixedProductVersion))$") {
    throw "Windows VERSIONINFO metadata was not written exactly as requested."
}
Write-Host "Configured Runner.rc: CompanyName=NotDev, ProductName=$ProductName, ProductVersion=$ProductVersion; FileVersion string is absent; fixed versions are File=0.0.0.0 and Product=$fixedProductVersion."

    if ($pubspecVersion.Count -ne 1) { throw "Could not resolve one numeric app version from pubspec.yaml." }
    $ProductVersion = $pubspecVersion[0].Matches[0].Groups[1].Value
}

$versionParts = $ProductVersion.Split('.')
if ($versionParts.Count -ne 3 -or ($versionParts | Where-Object { $_ -notmatch '^\d+$' })) {
    throw "ProductVersion must be a numeric X.Y.Z value; got '$ProductVersion'."
}
$fixedProductVersion = "$($versionParts[0]),$($versionParts[1]),$($versionParts[2]),0"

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

# Keep the file version numeric resource at 0.0.0.0; ProductVersion follows X.Y.Z.
$rcSource = [regex]::Replace($rcSource, '(?m)^[ \t]*FILEVERSION[ \t]+.*$', ' FILEVERSION 0,0,0,0')
$rcSource = [regex]::Replace($rcSource, '(?m)^[ \t]*PRODUCTVERSION[ \t]+.*$', " PRODUCTVERSION $fixedProductVersion")

$expectedProductName = 'VALUE "ProductName", "' + $ProductName + '\0"'
$expectedProductVersion = 'VALUE "ProductVersion", "' + $ProductVersion + '\0"'
if ($rcSource -match 'VALUE "FileDescription"|VALUE "FileVersion"|VALUE "Comments"' -or
    !$rcSource.Contains($expectedProductName) -or
    !$rcSource.Contains($expectedProductVersion) -or
    !$rcSource.Contains('VALUE "CompanyName", "NotDev\0"') -or
    $rcSource -notmatch '(?m)^[ \t]*FILEVERSION 0,0,0,0$' -or
    $rcSource -notmatch "(?m)^[ \t]*PRODUCTVERSION $([regex]::Escape($fixedProductVersion))$") {
    throw "Windows VERSIONINFO metadata did not match the requested product fields."
}

[System.IO.File]::WriteAllText($rc, $rcSource, [System.Text.UTF8Encoding]::new($false))
$written = Get-Content $rc -Raw
if (!$written.Contains($expectedProductName) -or
    !$written.Contains($expectedProductVersion) -or
    !$written.Contains('VALUE "CompanyName", "NotDev\0"') -or
    $written -notmatch '(?m)^[ \t]*FILEVERSION 0,0,0,0$' -or
    $written -notmatch "(?m)^[ \t]*PRODUCTVERSION $([regex]::Escape($fixedProductVersion))$") {
    throw "Windows VERSIONINFO metadata was not written exactly as requested."
}
Write-Host "Configured Runner.rc: CompanyName=NotDev, ProductName=$ProductName, ProductVersion=$ProductVersion; FileVersion string is absent; fixed versions are File=0.0.0.0 and Product=$fixedProductVersion."
