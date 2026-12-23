# UnrealEngineMCP Windows installer (from a local clone)
# Installs uv if needed, syncs the project, and optional MCP client config.
# Save this file as UTF-8 without BOM. A BOM breaks Windows PowerShell 5.1 parsers.

$ErrorActionPreference = "Stop"
$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot "..\..")

Write-Host "UnrealEngineMCP installer for Windows" -ForegroundColor Cyan

# Adds the folders that installers put on PATH and keeps the entries this session already has.
function Refresh-Path {
    $paths = @(
        [Environment]::GetEnvironmentVariable("Path", "Machine"),
        [Environment]::GetEnvironmentVariable("Path", "User"),
        (Join-Path $env:USERPROFILE ".local\bin"),
        (Join-Path $env:ProgramFiles "Git\cmd"),
        (Join-Path $env:ProgramFiles "nodejs"),
        (Join-Path $env:APPDATA "npm"),
        (Join-Path $env:LOCALAPPDATA "pnpm"),
        (Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Links"),
        $env:Path
    )
    $env:Path = (($paths -join ";") -split ";" | Where-Object { $_ } | Select-Object -Unique) -join ";"
}

# Returns the path of the first copy of a program that really runs. This skips the Microsoft
# Store placeholder for python, and the .ps1 versions of npm and pnpm, which the default
# Windows execution policy blocks.
function Find-Program([string]$Name) {
    $ErrorActionPreference = "Continue"  # error output of a program must not stop the installer
    foreach ($command in @(Get-Command $Name -CommandType Application -All -ErrorAction SilentlyContinue)) {
        try { $output = & $command.Source --version 2>$null } catch { continue }
        if ($LASTEXITCODE -eq 0 -and $output) { return $command.Source }
    }
}

# Check the program again afterwards: winget also reports an error when nothing had to be done.
function Install-WithWinget([string]$PackageId, [string]$DisplayName) {
    $winget = Find-Program "winget"
    if (-not $winget) { return }
    Write-Host "Installing $DisplayName via winget ($PackageId)..."
    & $winget install "--id=$PackageId" -e --source winget --accept-package-agreements --accept-source-agreements | Out-Host
    Refresh-Path
}

function Ensure-Git {
    if (Find-Program "git") { return }
    Install-WithWinget "Git.Git" "Git for Windows"
    if (-not (Find-Program "git")) {
        throw "git is required and could not be auto-installed. Install Git for Windows (https://git-scm.com/download/win), open a new terminal, and re-run."
    }
}

function Ensure-Uv {
    if (Find-Program "uv") { return }
    Install-WithWinget "astral-sh.uv" "uv"
    if (-not (Find-Program "uv")) {
        Write-Host "winget install failed or unavailable; trying uv bootstrap script..."
        # A separate process, because the script refuses to run under the default execution policy.
        powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "irm https://astral.sh/uv/install.ps1 | iex" | Out-Host
        Refresh-Path
    }
    if (-not (Find-Program "uv")) {
        throw "uv not found after install. Open a new terminal and re-run."
    }
}

function Ensure-Python {
    if ((Find-Program "python") -or (Find-Program "py")) { return }
    Install-WithWinget "Python.Python.3.12" "Python 3.12"
    if (-not ((Find-Program "python") -or (Find-Program "py"))) {
        Write-Warning "Python could not be auto-installed. Continuing because uv downloads and manages Python for this project."
    }
}

function Ensure-Node {
    if (Find-Program "node") { return }
    Install-WithWinget "OpenJS.NodeJS.LTS" "Node.js LTS"
    if (-not (Find-Program "node")) {
        Write-Warning "Node.js could not be auto-installed. Install Node.js LTS manually if needed: https://nodejs.org"
    }
}

function Ensure-Pnpm {
    if (Find-Program "pnpm") { return }
    $npm = Find-Program "npm"
    if ($npm) {
        Write-Host "Installing pnpm via npm..."
        & $npm install -g pnpm@10 | Out-Host
        Refresh-Path
    }
    if (-not (Find-Program "pnpm")) { Install-WithWinget "pnpm.pnpm" "pnpm" }
    if (-not (Find-Program "pnpm")) {
        Write-Warning "pnpm could not be auto-installed. Run 'npm install -g pnpm@10' in a new terminal if needed."
    }
}

function Save-JsonNoBom([string]$Path, $Object) {
    $text = $Object | ConvertTo-Json -Depth 20
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($Path, $text + [Environment]::NewLine, $utf8NoBom)
}

Write-Host "Checking and auto-installing prerequisites (Git, uv, Python, Node.js, pnpm)..."
Ensure-Git
Ensure-Uv
Ensure-Python
Ensure-Node
Ensure-Pnpm
Set-Location $RepoRoot
Write-Host "Syncing project with uv (Python + deps from uv.lock)..."
uv sync
if ($LASTEXITCODE -ne 0) { throw "uv sync failed (exit code $LASTEXITCODE)." }

function Add-McpServer([string]$ConfigPath) {
    if (-not (Test-Path $ConfigPath)) { return $false }
    $backup = "$ConfigPath.ue-mcp.bak"
    Copy-Item $ConfigPath $backup -Force
    $json = Get-Content $ConfigPath -Raw | ConvertFrom-Json
    if (-not $json.mcpServers) {
        $json | Add-Member -NotePropertyName mcpServers -NotePropertyValue (@{}) -Force
    }
    $entry = [pscustomobject]@{
        command = "uv"
        args = @("run", "--directory", "$RepoRoot", "unreal-engine-mcp")
        env  = [pscustomobject]@{
            UNREAL_ENGINE_MCP_HOST = "127.0.0.1"
            UNREAL_ENGINE_MCP_PORT = "55557"
            UNREAL_ENGINE_MCP_SECURITY_MODE = "safe"
        }
    }
    $json.mcpServers | Add-Member -NotePropertyName unreal-engine-mcp -NotePropertyValue $entry -Force
    Save-JsonNoBom $ConfigPath $json
    Write-Host "Updated $ConfigPath (backup: $backup)"
    return $true
}

$cursor = Join-Path $env:USERPROFILE ".cursor\mcp.json"
$claude = Join-Path $env:APPDATA "Claude\claude_desktop_config.json"
[void](Add-McpServer $cursor)
[void](Add-McpServer $claude)

Write-Host ""
Write-Host "Next steps:" -ForegroundColor Green
Write-Host '1. uv run python scripts/install_plugin.py --project "D:\Path\To\YourProject.uproject"'
Write-Host "2. Open Unreal, enable UnrealEngineMCP and Editor Scripting Utilities, then compile/restart"
Write-Host "3. Restart your MCP client (Cursor / Claude Desktop)"
Write-Host "Done."
