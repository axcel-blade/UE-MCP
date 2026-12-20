# UnrealEngineMCP Windows installer (from a local clone)
# Installs uv if needed, syncs the project, and optional MCP client config.
# Save this file as UTF-8 without BOM. A BOM breaks Windows PowerShell 5.1 parsers.

$ErrorActionPreference = "Stop"
$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot "..\..")

Write-Host "UnrealEngineMCP installer for Windows" -ForegroundColor Cyan

function Refresh-Path {
    $paths = @(
        [System.Environment]::GetEnvironmentVariable("Path", "Machine"),
        [System.Environment]::GetEnvironmentVariable("Path", "User"),
        (Join-Path $env:USERPROFILE ".local\bin"),
        (Join-Path $env:ProgramFiles "Git\cmd"),
        (Join-Path $env:ProgramFiles "nodejs"),
        (Join-Path $env:APPDATA "npm"),
        (Join-Path $env:LOCALAPPDATA "pnpm")
    ) | Where-Object { $_ -and (Test-Path $_ -ErrorAction SilentlyContinue) -or ($_ -match ';') }
    $env:Path = ($paths -join ";")
}

function Install-WithWinget([string]$PackageId, [string]$DisplayName) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        return $false
    }
    Write-Host "Installing $DisplayName via winget ($PackageId)..."
    winget install --id=$PackageId -e --accept-package-agreements --accept-source-agreements
    Refresh-Path
    return ($LASTEXITCODE -eq 0)
}

function Ensure-Git {
    if (Get-Command git -ErrorAction SilentlyContinue) { return }
    [void](Install-WithWinget "Git.Git" "Git for Windows")
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        throw "git is required and could not be auto-installed. Install Git for Windows (https://git-scm.com/download/win), open a new terminal, and re-run."
    }
}

function Ensure-Uv {
    if (Get-Command uv -ErrorAction SilentlyContinue) { return }
    Write-Host "Installing uv..."
    $installed = $false
    try {
        $installed = Install-WithWinget "astral-sh.uv" "uv"
    } catch {
        $installed = $false
    }
    if (-not $installed -or -not (Get-Command uv -ErrorAction SilentlyContinue)) {
        Write-Host "winget install failed or unavailable; trying uv bootstrap script..."
        irm https://astral.sh/uv/install.ps1 | iex
        Refresh-Path
    }
    if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
        throw "uv not found after install. Open a new terminal and re-run."
    }
}

function Ensure-Python {
    if (Get-Command python -ErrorAction SilentlyContinue) { return }
    if (Get-Command py -ErrorAction SilentlyContinue) { return }
    Write-Host "Python not found; installing Python 3.12..."
    try {
        [void](Install-WithWinget "Python.Python.3.12" "Python 3.12")
    } catch {
        Write-Warning "Could not auto-install Python via winget. uv will manage Python automatically for the project."
    }
    if (-not (Get-Command python -ErrorAction SilentlyContinue) -and -not (Get-Command py -ErrorAction SilentlyContinue)) {
        Write-Warning "python is not on PATH yet. Continuing because uv can download and manage Python for this repo."
    }
}

function Ensure-Node {
    if (Get-Command node -ErrorAction SilentlyContinue) { return }
    Write-Host "Node.js not found; installing Node.js LTS..."
    try {
        [void](Install-WithWinget "OpenJS.NodeJS.LTS" "Node.js LTS")
    } catch {
        Write-Warning "Could not auto-install Node.js via winget. Install Node.js LTS manually if needed."
    }
    if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
        Write-Warning "node is not on PATH yet. You may need to open a new terminal after installation."
    }
}

function Ensure-Pnpm {
    if (Get-Command pnpm -ErrorAction SilentlyContinue) { return }
    Write-Host "pnpm not found; installing pnpm..."
    $installed = $false
    try {
        $installed = Install-WithWinget "pnpm.pnpm" "pnpm"
    } catch {
        $installed = $false
    }
    if ((-not $installed -or -not (Get-Command pnpm -ErrorAction SilentlyContinue)) -and (Get-Command npm -ErrorAction SilentlyContinue)) {
        Write-Host "Trying npm install -g pnpm..."
        npm install -g pnpm
        Refresh-Path
    }
    if (-not (Get-Command pnpm -ErrorAction SilentlyContinue)) {
        Write-Warning "pnpm could not be auto-installed. Open a new terminal and run 'npm install -g pnpm' if needed."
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
