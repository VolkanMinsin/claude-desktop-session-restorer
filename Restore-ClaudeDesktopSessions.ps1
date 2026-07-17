[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter()]
    [ValidateSet('Preview', 'Restore')]
    [string]$Mode = 'Preview',

    [Parameter()]
    [string]$ClaudeDataPath = (Join-Path $HOME '.claude'),

    [Parameter()]
    [string]$DesktopDataPath = (Join-Path $env:APPDATA 'Claude'),

    [Parameter()]
    [switch]$IncludeSubagents,

    [Parameter()]
    [switch]$NoBackup
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-FirstTextContent {
    param([object]$Content)

    if ($null -eq $Content) { return '' }
    if ($Content -is [string]) { return $Content }

    $parts = @()
    foreach ($item in @($Content)) {
        if ($null -ne $item -and $item.PSObject.Properties.Name -contains 'text' -and $item.text) {
            $parts += [string]$item.text
        }
    }
    return ($parts -join ' ')
}

function Get-SessionMetadata {
    param([Parameter(Mandatory)][System.IO.FileInfo]$File)

    $cwd = $null
    $sessionId = $File.BaseName
    $title = $null
    $firstPrompt = $null
    $createdAt = $null
    $lastActivityAt = $null
    $completedTurns = 0

    foreach ($line in [System.IO.File]::ReadLines($File.FullName)) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }

        try { $record = $line | ConvertFrom-Json -ErrorAction Stop }
        catch { continue }

        if (-not $cwd -and $record.PSObject.Properties.Name -contains 'cwd' -and $record.cwd) {
            $cwd = [string]$record.cwd
        }

        if ($record.PSObject.Properties.Name -contains 'sessionId' -and $record.sessionId) {
            $sessionId = [string]$record.sessionId
        }

        if ($record.PSObject.Properties.Name -contains 'timestamp' -and $record.timestamp) {
            try {
                $ms = [DateTimeOffset]::Parse([string]$record.timestamp).ToUnixTimeMilliseconds()
                if ($null -eq $createdAt -or $ms -lt $createdAt) { $createdAt = $ms }
                if ($null -eq $lastActivityAt -or $ms -gt $lastActivityAt) { $lastActivityAt = $ms }
            } catch { }
        }

        if ($record.PSObject.Properties.Name -contains 'type') {
            if ($record.type -eq 'custom-title' -and $record.PSObject.Properties.Name -contains 'customTitle' -and $record.customTitle) {
                $title = [string]$record.customTitle
            }

            if ($record.type -eq 'user') {
                $completedTurns++
                if (-not $firstPrompt -and $record.PSObject.Properties.Name -contains 'message' -and $record.message) {
                    if ($record.message.PSObject.Properties.Name -contains 'content') {
                        $candidate = Get-FirstTextContent $record.message.content
                        if (-not [string]::IsNullOrWhiteSpace($candidate)) { $firstPrompt = $candidate }
                    }
                }
            }
        }
    }

    if (-not $cwd) { return $null }

    if (-not $title) {
        if ($firstPrompt) {
            $clean = ($firstPrompt -replace '\s+', ' ').Trim()
            $title = $clean.Substring(0, [Math]::Min(80, $clean.Length))
        } else {
            $title = 'Recovered session'
        }
    }

    if ($null -eq $createdAt) {
        $createdAt = [DateTimeOffset]$File.CreationTimeUtc
        $createdAt = $createdAt.ToUnixTimeMilliseconds()
    }
    if ($null -eq $lastActivityAt) {
        $lastActivityAt = [DateTimeOffset]$File.LastWriteTimeUtc
        $lastActivityAt = $lastActivityAt.ToUnixTimeMilliseconds()
    }

    [PSCustomObject]@{
        File            = $File
        SessionId       = $sessionId
        Cwd             = $cwd
        Title           = $title
        CreatedAt       = [int64]$createdAt
        LastActivityAt  = [int64]$lastActivityAt
        CompletedTurns  = [int]$completedTurns
    }
}

$projectsPath = Join-Path $ClaudeDataPath 'projects'
$sessionsRoot = Join-Path $DesktopDataPath 'claude-code-sessions'

if (-not (Test-Path -LiteralPath $projectsPath)) {
    throw "Claude Code projects folder was not found: $projectsPath"
}
if (-not (Test-Path -LiteralPath $sessionsRoot)) {
    throw "Claude Desktop session metadata folder was not found: $sessionsRoot"
}

$templateFile = Get-ChildItem -LiteralPath $sessionsRoot -Recurse -File -Filter 'local_*.json' |
    Select-Object -First 1

if (-not $templateFile) {
    throw @"
No Claude Desktop session template was found under:
$sessionsRoot

Open Claude Desktop, create one temporary Code session, close Claude Desktop completely, and run this script again.
"@
}

try { $template = Get-Content -LiteralPath $templateFile.FullName -Raw -Encoding UTF8 | ConvertFrom-Json }
catch { throw "Could not parse the Desktop template file: $($templateFile.FullName)" }

$targetFolder = $templateFile.DirectoryName
$existingCliIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
Get-ChildItem -LiteralPath $sessionsRoot -Recurse -File -Filter 'local_*.json' | ForEach-Object {
    try {
        $entry = Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($entry.cliSessionId) { [void]$existingCliIds.Add([string]$entry.cliSessionId) }
    } catch { }
}

$transcriptFiles = Get-ChildItem -LiteralPath $projectsPath -Recurse -File -Filter '*.jsonl'
if (-not $IncludeSubagents) {
    $transcriptFiles = $transcriptFiles | Where-Object { $_.FullName -notmatch '[\\/]subagents[\\/]' }
}

$candidates = foreach ($file in $transcriptFiles) {
    $metadata = Get-SessionMetadata -File $file
    if ($metadata -and -not $existingCliIds.Contains($metadata.SessionId)) { $metadata }
}
$candidates = @($candidates | Sort-Object LastActivityAt)

Write-Host "Found $($candidates.Count) session(s) not currently registered in Claude Desktop." -ForegroundColor Cyan
$candidates | Select-Object @{n='Project';e={$_.Cwd}}, Title, @{n='SessionId';e={$_.SessionId}}, CompletedTurns |
    Format-Table -AutoSize

if ($Mode -eq 'Preview') {
    Write-Host 'Preview only. No files were changed.' -ForegroundColor Yellow
    return
}

if ($candidates.Count -eq 0) {
    Write-Host 'Nothing to restore.' -ForegroundColor Green
    return
}

if (-not $NoBackup) {
    $backupParent = Join-Path $DesktopDataPath 'session-restorer-backups'
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backupPath = Join-Path $backupParent "claude-code-sessions-$stamp"
    New-Item -ItemType Directory -Path $backupParent -Force | Out-Null
    Copy-Item -LiteralPath $sessionsRoot -Destination $backupPath -Recurse -Force
    Write-Host "Backup created: $backupPath" -ForegroundColor Green
}

$created = 0
foreach ($item in $candidates) {
    $restored = $template | ConvertTo-Json -Depth 100 | ConvertFrom-Json
    $newId = 'local_' + [guid]::NewGuid().ToString()

    $restored.sessionId      = $newId
    $restored.cliSessionId   = $item.SessionId
    $restored.cwd            = $item.Cwd
    $restored.originCwd      = $item.Cwd
    $restored.createdAt      = $item.CreatedAt
    $restored.lastActivityAt = $item.LastActivityAt
    $restored.lastFocusedAt  = $item.LastActivityAt
    $restored.title          = $item.Title
    $restored.titleSource    = 'restored'
    $restored.completedTurns = $item.CompletedTurns
    $restored.isArchived     = $false

    $targetFile = Join-Path $targetFolder "$newId.json"
    if ($PSCmdlet.ShouldProcess($targetFile, "Register Claude Code session $($item.SessionId)")) {
        $json = $restored | ConvertTo-Json -Depth 100
        [System.IO.File]::WriteAllText($targetFile, $json, [System.Text.UTF8Encoding]::new($false))
        $created++
    }
}

Write-Host "Created $created Claude Desktop sidebar record(s)." -ForegroundColor Green
Write-Host 'Open Claude Desktop and verify the restored sessions.' -ForegroundColor Cyan
