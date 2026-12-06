<#
  Starts the CGV Booking System in one terminal:
    backend  http://localhost:5000/api   (Bun + ElysiaJS)
    frontend http://localhost:5173       (React + Vite)

  .\start.ps1            prepare and start both apps (Ctrl+C stops both)
  .\start.ps1 -ResetDb   first rebuild cgv_booking_system from sql\run_all.sql
                         (drops the database: all changed data is lost)

  The MySQL login comes from app\backend\.env (DB_HOST, DB_PORT, DB_USER, DB_PASSWORD).
#>
param([switch]$ResetDb)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot

if (-not (Get-Command bun -ErrorAction SilentlyContinue)) {
    throw 'Bun is not installed. Install it from https://bun.sh, then open a new terminal.'
}

# 1. .env files (they are not in git, so a fresh clone has none)
foreach ($app in 'backend', 'frontend') {
    $dir = Join-Path $root "app\$app"
    if (-not (Test-Path "$dir\.env")) {
        Copy-Item "$dir\.env.example" "$dir\.env"
        Write-Host "Created app\$app\.env from .env.example"
    }
}

$dbConfig = @{}
foreach ($line in Get-Content "$root\app\backend\.env") {
    if ($line -match '^\s*([A-Za-z_]+)\s*=\s*(.*?)\s*$') { $dbConfig[$Matches[1]] = $Matches[2] }
}
if ($dbConfig['DB_PASSWORD'] -eq 'your_mysql_password') {
    throw 'Set DB_PASSWORD in app\backend\.env to your MySQL root password, then run again.'
}

# 2. Dependencies (only when node_modules is missing)
foreach ($app in 'backend', 'frontend') {
    $dir = Join-Path $root "app\$app"
    if (-not (Test-Path "$dir\node_modules")) {
        Write-Host "Installing app\$app dependencies..."
        Push-Location $dir
        try { bun install; if ($LASTEXITCODE) { throw "bun install failed in app\$app" } }
        finally { Pop-Location }
    }
}

# 3. Optional database rebuild
if ($ResetDb) {
    $mysql = (Get-Command mysql -ErrorAction SilentlyContinue).Source
    if (-not $mysql) {
        $mysql = Get-ChildItem "$env:ProgramFiles\MySQL\MySQL Server *\bin\mysql.exe" -ErrorAction SilentlyContinue |
            Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
    }
    if (-not $mysql) { throw 'mysql.exe not found. Add the MySQL bin folder to PATH.' }

    $dbHost = if ($dbConfig['DB_HOST']) { $dbConfig['DB_HOST'] } else { '127.0.0.1' }
    $dbPort = if ($dbConfig['DB_PORT']) { $dbConfig['DB_PORT'] } else { '3306' }
    $dbUser = if ($dbConfig['DB_USER']) { $dbConfig['DB_USER'] } else { 'root' }

    Write-Host 'Rebuilding cgv_booking_system from sql\run_all.sql...'
    # run_all.sql loads the other files with relative SOURCE paths, so run it from sql\.
    Push-Location (Join-Path $root 'sql')
    $env:MYSQL_PWD = $dbConfig['DB_PASSWORD']   # keeps the password off the command line
    try {
        & $mysql -h $dbHost -P $dbPort -u $dbUser --default-character-set=utf8mb4 -e 'source run_all.sql'
        if ($LASTEXITCODE) { throw 'run_all.sql failed (see the MySQL error above).' }
    }
    finally {
        Remove-Item Env:MYSQL_PWD -ErrorAction SilentlyContinue
        Pop-Location
    }
    Write-Host 'Database ready.'
}

# 4. Start both apps
Set-Location $root
Write-Host 'Starting backend (http://localhost:5000/api) and frontend (http://localhost:5173)...'
bun run dev
exit $LASTEXITCODE
