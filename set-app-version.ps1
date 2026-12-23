# Announces a new version of the app on the live game server, so the older apps on players'
# phones offer the update when they start. Start it with set-app-version.bat.
#
# It writes one row in the live database (table app_releases, see backend\src\models\
# AppRelease.js), so no deployment is needed and nobody's game is interrupted; the server
# reads it again within a minute. The database address is the one deploy-cloudflare.bat keeps
# in backend\.env.cloudflare.json (or backend\.env.neon).
#
# Only Android is announced here, the one store the game is in. The version is the
# config/version of godot\project.godot that the new build was made with.

$ErrorActionPreference = "Stop"
$Backend = Join-Path $PSScriptRoot "backend"
$SecretsFile = Join-Path $Backend ".env.cloudflare.json"
$NeonFile = Join-Path $Backend ".env.neon"

function Stop-Script([string]$Message) {
    Write-Host ""
    Write-Host $Message -ForegroundColor Red
    exit 1
}

# The live database: the address the game server itself uses, else the one in .env.neon
function Get-LiveDatabase {
    if (Test-Path $SecretsFile) {
        $settings = Get-Content $SecretsFile -Raw | ConvertFrom-Json
        if ($settings.DATABASE_URL) { return $settings.DATABASE_URL }
    }
    if (Test-Path $NeonFile) {
        foreach ($line in Get-Content $NeonFile) {
            if ($line -match '^\s*(NEON_DATABASE_URL|DATABASE_URL)\s*=\s*"?([^"]+)"?\s*$') { return ($Matches[2].Trim() -split '\?')[0] }
        }
    }
    return ""
}

if (-not (Get-Command node -ErrorAction SilentlyContinue)) { Stop-Script "Node.js was not found. Install it from nodejs.org (version 20 or newer)." }
$database = Get-LiveDatabase
if (-not $database) { Stop-Script "The live database address was not found: run deploy-cloudflare.bat once first." }

# The first word may be the version alone: android is the only store
$arguments = @($args)
if ($arguments.Count -gt 0 -and $arguments[0] -match '^\d') { $arguments = @("android") + $arguments }

Push-Location $Backend
$env:DATABASE_URL = $database
try {
    node src/database/app-version.js @arguments
    if ($LASTEXITCODE -ne 0) { Stop-Script "Nothing was changed." }
} finally {
    Remove-Item Env:DATABASE_URL -ErrorAction SilentlyContinue
    Pop-Location
}
