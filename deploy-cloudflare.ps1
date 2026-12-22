# Puts the game server live on Cloudflare (a Worker and its GameServer Durable Object, see
# backend/wrangler.jsonc) and keeps it up to date. Start it with deploy-cloudflare.bat.
#
# The first run logs in to Cloudflare in the browser, asks for the two names shown on the
# privacy policy, takes the database address from backend\.env.neon (or asks for it) and makes
# the login secret. They are kept in backend\.env.cloudflare.json on this PC (git-ignored) and
# uploaded with every deployment. To send real SMS codes, add TWILIO_ACCOUNT_SID,
# TWILIO_AUTH_TOKEN and TWILIO_VERIFY_SERVICE_SID to that file.
#
# Every run then prepares the database tables (safe to repeat, as Render did at every start)
# and deploys the code. A deployment restarts the game server: players see "Reconnecting..."
# for a few seconds and the games in progress carry on.
#
# Cloudflare plan: Workers Paid (5 USD a month) is the one to use. The free plan allows
# 100,000 requests a day, and every 20 messages a phone sends over its game connection count
# as one: voice chat alone sends 25 a second for each player talking.

$ErrorActionPreference = "Stop"
$Backend = Join-Path $PSScriptRoot "backend"
$SecretsFile = Join-Path $Backend ".env.cloudflare.json"
$NeonFile = Join-Path $Backend ".env.neon"

function Stop-Deploy([string]$Message) {
    Write-Host ""
    Write-Host $Message -ForegroundColor Red
    exit 1
}

function New-Secret([int]$Bytes) {
    $buffer = New-Object byte[] $Bytes
    [Security.Cryptography.RandomNumberGenerator]::Fill($buffer)
    return -join ($buffer | ForEach-Object { $_.ToString("x2") })
}

# The database address from backend\.env.neon (NEON_DATABASE_URL or DATABASE_URL), if it is there
function Get-NeonAddress {
    if (-not (Test-Path $NeonFile)) { return "" }
    foreach ($line in Get-Content $NeonFile) {
        if ($line -match '^\s*(NEON_DATABASE_URL|DATABASE_URL)\s*=\s*"?([^"]+)"?\s*$') { return $Matches[2].Trim() }
    }
    return ""
}

if (-not (Get-Command node -ErrorAction SilentlyContinue)) { Stop-Deploy "Node.js was not found. Install it from nodejs.org (version 20 or newer)." }

Push-Location $Backend
try {
    $env:WRANGLER_HIDE_BANNER = "true"
    if (-not (Test-Path (Join-Path $Backend "node_modules\wrangler"))) {
        Write-Host "Installing the server's packages..."
        npm install --no-audit --no-fund
        if ($LASTEXITCODE -ne 0) { Stop-Deploy "npm install failed." }
    }

    # ---------- Cloudflare login ----------
    # (cmd joins wrangler's two outputs: PowerShell would stop at the first line on stderr)
    $who = (cmd /c "npx wrangler whoami 2>&1" | Out-String)
    if ($who -match "not authenticated") {
        Write-Host "Log in to Cloudflare in the browser window that opens..."
        npx wrangler login
        if ($LASTEXITCODE -ne 0) { Stop-Deploy "The Cloudflare login did not finish." }
    }

    # ---------- the server's secrets, made once ----------
    if (-not (Test-Path $SecretsFile)) {
        Write-Host "First deployment: a few details for the privacy policy and the terms."
        $owner = Read-Host "Who publishes the app (a person or company name, shown as the legal owner)"
        $support = Read-Host "Support email address players can write to"
        if (-not $owner -or -not $support) { Stop-Deploy "Both are needed; nothing was changed." }
        $database = Get-NeonAddress
        if ($database) {
            Write-Host "The database address is taken from backend\.env.neon."
        } else {
            $database = Read-Host "The Neon database address (Neon > Connect, connection pooling off; starts with postgresql://)"
        }
        if ($database -notmatch '^postgres(ql)?://') { Stop-Deploy "That is not a database address; nothing was changed." }
        # As on Render: without the ?sslmode=... tail (the server turns SSL on by itself)
        $database = ($database -split '\?')[0]
        $secrets = [ordered]@{
            DATABASE_URL  = $database
            JWT_SECRET    = New-Secret 48
            LEGAL_OWNER   = $owner
            SUPPORT_EMAIL = $support
        }
        # Written without a byte order mark, which wrangler would not read
        [IO.File]::WriteAllText($SecretsFile, ($secrets | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
        Write-Host "Saved in backend\.env.cloudflare.json. Keep that file private."
    }
    $settings = Get-Content $SecretsFile -Raw | ConvertFrom-Json
    if (-not $settings.DATABASE_URL) { Stop-Deploy "backend\.env.cloudflare.json has no DATABASE_URL." }

    # ---------- the database tables ----------
    Write-Host "Preparing the database tables..."
    $env:DATABASE_URL = $settings.DATABASE_URL
    try {
        node src/database/migrate.js
        if ($LASTEXITCODE -ne 0) { Stop-Deploy "Preparing the database failed; nothing was deployed." }
    } finally {
        Remove-Item Env:DATABASE_URL -ErrorAction SilentlyContinue
    }

    # ---------- the code ----------
    Write-Host "Deploying to Cloudflare..."
    $lines = cmd /c "npx wrangler deploy --secrets-file .env.cloudflare.json 2>&1"
    $failed = $LASTEXITCODE -ne 0
    $lines | ForEach-Object { Write-Host $_ }
    if ($failed) { Stop-Deploy "The deployment failed (see above)." }
    $output = $lines | Out-String

    if ($output -match '(https://[a-z0-9.-]+\.workers\.dev)') {
        $url = $Matches[1]
        Write-Host ""
        Write-Host "The game server is at $url" -ForegroundColor Green
        try {
            $health = Invoke-RestMethod "$url/health" -TimeoutSec 30
            Write-Host "Health check: $($health.status)" -ForegroundColor Green
        } catch {
            Write-Host "The health check did not answer yet; open $url/health in a moment." -ForegroundColor Yellow
        }
        Write-Host "The apps reach it once RELEASE_SERVER_URL in godot\autoload\config.gd is this address (or your own domain) and a new build is in the stores."
    }
} finally {
    Pop-Location
}
