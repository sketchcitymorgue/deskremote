# Adds your installed Steam and Epic games, and any shortcuts in "My other games", to Sunshine.
# Nothing already in Sunshine is changed. The old list is saved next to it first.
param(
    [string]$AppsFile = "$env:ProgramFiles\Sunshine\config\apps.json",
    [string]$SteamPath = "",
    [string]$EpicManifests = "$env:ProgramData\Epic\EpicGamesLauncher\Data\Manifests",
    [string]$ShortcutFolder = (Join-Path $PSScriptRoot "My other games"),
    [switch]$NoRestart
)
$ErrorActionPreference = "Stop"
$utf8 = New-Object System.Text.UTF8Encoding($false)

if (-not (Test-Path -LiteralPath $AppsFile)) {
    Write-Host "Sunshine's game list wasn't found at $AppsFile"
    Write-Host "Install Sunshine, open it once, then run this again."
    exit 1
}

$found = New-Object System.Collections.ArrayList
function Add-Found($name, $fields) {
    $entry = [ordered]@{ name = $name }
    foreach ($key in $fields.Keys) { $entry[$key] = $fields[$key] }
    [void]$found.Add([pscustomobject]$entry)
}

# --- Steam
if (-not $SteamPath) {
    foreach ($key in "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam", "HKLM:\SOFTWARE\Valve\Steam") {
        $value = Get-ItemProperty -Path $key -Name InstallPath -ErrorAction SilentlyContinue
        if ($value) { $SteamPath = $value.InstallPath; break }
    }
}
if ($SteamPath -and (Test-Path -LiteralPath $SteamPath)) {
    Add-Found "Steam Big Picture" ([ordered]@{
        detached = @("steam://open/bigpicture")
        "prep-cmd" = @([ordered]@{ do = ""; undo = "steam://close/bigpicture"; elevated = $false })
        "image-path" = "steam.png"
    })
    $libraries = @($SteamPath)
    $vdf = Join-Path $SteamPath "steamapps/libraryfolders.vdf"
    if (Test-Path -LiteralPath $vdf) {
        $text = [IO.File]::ReadAllText($vdf)
        foreach ($m in [regex]::Matches($text, '"path"\s+"([^"]+)"')) {
            $libraries += $m.Groups[1].Value.Replace("\\", "\")
        }
    }
    $seen = @{}
    foreach ($library in $libraries) {
        $folder = Join-Path $library "steamapps"
        if (-not (Test-Path -LiteralPath $folder)) { continue }
        foreach ($file in Get-ChildItem -LiteralPath $folder -Filter "appmanifest_*.acf") {
            $text = [IO.File]::ReadAllText($file.FullName)
            $id = [regex]::Match($text, '"appid"\s+"(\d+)"').Groups[1].Value
            $name = [regex]::Match($text, '"name"\s+"([^"]+)"').Groups[1].Value
            if (-not $id -or -not $name -or $seen[$id]) { continue }
            if ($name -match '^(Steamworks|Proton|Steam Linux Runtime|SteamVR)') { continue }
            $seen[$id] = $true
            Add-Found $name ([ordered]@{ detached = @("steam://rungameid/$id"); "image-path" = "steam.png" })
        }
    }
}

# --- Epic
if (Test-Path -LiteralPath $EpicManifests) {
    foreach ($file in Get-ChildItem -LiteralPath $EpicManifests -Filter "*.item") {
        try { $item = [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json } catch { continue }
        if (-not $item.LaunchExecutable -or $item.AppCategories -notcontains "games") { continue }
        if ($item.MainGameAppName -and $item.MainGameAppName -ne $item.AppName) { continue } # add-ons
        $id = "$($item.CatalogNamespace)%3A$($item.CatalogItemId)%3A$($item.AppName)"
        Add-Found $item.DisplayName ([ordered]@{
            detached = @("com.epicgames.launcher://apps/$($id)?action=launch&silent=true")
        })
    }
}

# --- Everything else: shortcuts you copy into the folder
if (-not (Test-Path -LiteralPath $ShortcutFolder)) { [void](New-Item -ItemType Directory -Path $ShortcutFolder) }
$links = @(Get-ChildItem -LiteralPath $ShortcutFolder -Filter "*.lnk")
if ($links.Count) {
    $shell = New-Object -ComObject WScript.Shell
    foreach ($link in $links) {
        $target = $shell.CreateShortcut($link.FullName)
        if (-not $target.TargetPath) { continue }
        $fields = [ordered]@{ cmd = ('"{0}" {1}' -f $target.TargetPath, $target.Arguments).Trim() }
        if ($target.WorkingDirectory) { $fields["working-dir"] = $target.WorkingDirectory }
        Add-Found $link.BaseName $fields
    }
}

# --- Save
$config = [IO.File]::ReadAllText($AppsFile) | ConvertFrom-Json
$existing = @($config.apps | Where-Object { $_ })
$names = @($existing | ForEach-Object { $_.name })
$new = @()
foreach ($entry in $found) {
    if ($names -notcontains $entry.name) { $new += $entry; $names += $entry.name }
}
if (-not $new.Count) { Write-Host "No new games found. Your list is up to date."; exit 0 }

Copy-Item -LiteralPath $AppsFile -Destination "$AppsFile.$(Get-Date -Format yyyyMMdd-HHmmss).backup"
if ($config.PSObject.Properties["apps"]) { $config.apps = $existing + $new }
else { $config | Add-Member -NotePropertyName apps -NotePropertyValue ($existing + $new) }
[IO.File]::WriteAllText($AppsFile, ($config | ConvertTo-Json -Depth 20), $utf8)

Write-Host "Added $($new.Count):"
$new | ForEach-Object { Write-Host "  $($_.name)" }
if (-not $NoRestart) {
    Restart-Service -Name SunshineService
    Write-Host "`nDone. Open DeskRemote on your iPhone to see them."
}
