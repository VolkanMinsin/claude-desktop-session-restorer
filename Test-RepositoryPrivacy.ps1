[CmdletBinding()]
param(
    [Parameter()]
    [string]$Path = $PSScriptRoot
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$extensions = @('.ps1', '.md', '.txt', '.json', '.yml', '.yaml', '.gitignore')
$files = Get-ChildItem -LiteralPath $Path -Recurse -File | Where-Object {
    $extensions -contains $_.Extension -or $_.Name -eq '.gitignore'
}

$patterns = [ordered]@{
    'Windows user profile path' = '(?i)[A-Z]:\\Users\\[^\\\s"'']+'
    'Email address'             = '(?i)\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b'
    'Anthropic API key'         = '\bsk-ant-[A-Za-z0-9_-]{12,}\b'
    'OpenAI-style API key'      = '\bsk-[A-Za-z0-9_-]{20,}\b'
    'GitHub token'              = '\b(?:ghp|github_pat)_[A-Za-z0-9_]{20,}\b'
    'AWS access key'            = '\bAKIA[0-9A-Z]{16}\b'
    'Private key header'        = '-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----'
    'Claude credentials file'   = '(?i)\.credentials\.json'
    'Real session metadata'     = '(?i)local_[0-9a-f]{8}-[0-9a-f-]{27}\.json'
    'Transcript/session UUID'   = '(?i)\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b'
}

$findings = @()
foreach ($file in $files) {
    $content = Get-Content -LiteralPath $file.FullName -Raw -ErrorAction SilentlyContinue
    foreach ($entry in $patterns.GetEnumerator()) {
        if ($content -match $entry.Value) {
            $findings += [PSCustomObject]@{
                File = $file.FullName
                Type = $entry.Key
                Match = $Matches[0]
            }
        }
    }
}

# UUIDs used as generated examples in documentation are disallowed by design.
# Runtime GUID generation in source code does not match the literal UUID pattern.
if ($findings.Count -gt 0) {
    $findings | Format-Table -AutoSize
    throw "Privacy scan failed with $($findings.Count) finding(s)."
}

Write-Host 'Privacy scan passed: no obvious personal paths, credentials, tokens, emails, or copied session IDs were found.' -ForegroundColor Green
