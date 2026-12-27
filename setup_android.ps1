$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
$ns = "http://schemas.android.com/apk/res/android"
$main = Join-Path $PSScriptRoot "android\app\src\main\AndroidManifest.xml"
$debug = Join-Path $PSScriptRoot "android\app\src\debug\AndroidManifest.xml"
if (!(Test-Path $main) -or !(Test-Path $debug)) {
    throw "Flutter Android platform files are missing. Run flutter create --platforms=android . first."
}
[xml]$xml = Get-Content -Raw $main
$manifest = $xml.DocumentElement
$permissions = @(
    "android.permission.INTERNET",
    "android.permission.READ_EXTERNAL_STORAGE",
    "android.permission.READ_MEDIA_IMAGES",
    "android.permission.READ_MEDIA_VIDEO",
    "android.permission.READ_MEDIA_VISUAL_USER_SELECTED"
)
foreach ($name in $permissions) {
    $element = @($manifest.SelectNodes("uses-permission") | Where-Object { $_.GetAttribute("name", $ns) -eq $name }) | Select-Object -First 1
    if (!$element) {
        $element = $xml.CreateElement("uses-permission")
        $element.SetAttribute("name", $ns, $name)
        [void]$manifest.InsertBefore($element, $manifest.SelectSingleNode("application"))
    }
    if ($name -eq "android.permission.READ_EXTERNAL_STORAGE") {
        $element.SetAttribute("maxSdkVersion", $ns, "32")
    }
}
$xml.Save($main)
[xml]$dbg = Get-Content -Raw $debug
$app = $dbg.DocumentElement.SelectSingleNode("application")
if (!$app) {
    $app = $dbg.CreateElement("application")
    [void]$dbg.DocumentElement.AppendChild($app)
}
# Cleartext only in debug builds for the USB-reversed loopback connection.
$app.SetAttribute("usesCleartextTraffic", $ns, "true")
$dbg.Save($debug)
Write-Host "Android photo permissions and debug USB backend access configured."

# Append project-specific exclusions without replacing Flutter's generated .gitignore.
$ignore = Join-Path $PSScriptRoot ".gitignore"
$rules = @(".venv/", "__pycache__/", "*.py[cod]", "*.sqlite", "*.sqlite3", "*.sqlite3-*", "*.db", "*.db-*", ".memora/", ".env", ".env.*", "*.log", "*.zip", "android/local.properties", "android/key.properties", "*.jks", "*.keystore", ".dart_tool/", "build/", ".idea/", "*.iml")
$existing = if (Test-Path $ignore) { @(Get-Content $ignore) } else { @() }
$missing = @($rules | Where-Object { $existing -notcontains $_ })
if ($missing.Count -gt 0) {
    Add-Content -Path $ignore -Value @("", "# Memora local-only files") 
    Add-Content -Path $ignore -Value $missing
}
Write-Host "Local caches, virtual environments and signing secrets excluded from Git."
