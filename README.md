# Claude Desktop Session Restorer

A cautious Windows PowerShell utility that rebuilds missing Claude Code entries in the Claude Desktop sidebar from local Claude Code transcript files.

This is useful when Claude Desktop is reinstalled or updated and Code sessions remain on disk but disappear from the sidebar. Similar loss-of-sidebar-history behavior has been reported publicly, while Claude Code itself supports persistent and resumable sessions.

> [!WARNING]
> This is an unofficial community tool. Claude Desktop's internal metadata format is not a documented public API and may change. Always use Preview mode first and keep a backup.

## What it does

- Reads transcript files from `.claude\projects`.
- Excludes `subagents` by default so the sidebar is not flooded with background-agent sessions.
- Recovers project path, custom title or first prompt, timestamps, and turn count.
- Uses one existing Claude Desktop Code session as a format template.
- Skips sessions already registered through `cliSessionId`.
- Creates a timestamped backup before restoring.
- Never copies transcript content into this repository or into generated sidebar metadata.

## Requirements

- Windows 10 or Windows 11.
- Windows PowerShell 5.1 or PowerShell 7.
- Claude Desktop with at least one Code session already visible.
- A local `.claude` folder or a backup of one.

## Important preparation

1. Close Claude Desktop completely.
2. Keep an untouched copy of the `.claude` backup.
3. Ensure Claude Desktop has at least one temporary Code session. The script uses its `local_*.json` metadata as a template for the current application version.

## Preview

From the repository folder:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\Restore-ClaudeDesktopSessions.ps1 -Mode Preview
```

To inspect a backup stored elsewhere:

```powershell
.\Restore-ClaudeDesktopSessions.ps1 `
  -Mode Preview `
  -ClaudeDataPath "D:\Backups\.claude"
```

Preview mode changes nothing.

## Restore

Close Claude Desktop, then run:

```powershell
.\Restore-ClaudeDesktopSessions.ps1 `
  -Mode Restore `
  -ClaudeDataPath "D:\Backups\.claude"
```

The script backs up Claude Desktop's current `claude-code-sessions` directory under:

```text
%APPDATA%\Claude\session-restorer-backups\
```

After completion, open Claude Desktop and verify the sidebar.

## Background-agent sessions

Claude can create many helper sessions under `subagents`. They normally should not appear as separate sidebar conversations. The restorer excludes them unless explicitly requested:

```powershell
.\Restore-ClaudeDesktopSessions.ps1 -Mode Preview -IncludeSubagents
```

Using `-IncludeSubagents` can create hundreds or thousands of sidebar entries and is not recommended.

## Privacy check before publishing or contributing

Run:

```powershell
.\Test-RepositoryPrivacy.ps1
```

The scanner fails when it detects common personal paths, email addresses, credentials, API keys, copied session IDs, or real Desktop metadata filenames.

Do not commit any of the following:

- `.claude` directories
- transcript `.jsonl` files
- `local_*.json` files
- `.credentials.json`
- screenshots containing project names or account details
- logs or generated backups

## Limitations

- The transcript file must still exist. A `sessions-index.json` entry alone cannot reconstruct a full conversation.
- Project grouping follows the transcript's recorded working directory (`cwd`). Older sidebar grouping that existed only in deleted Desktop metadata cannot always be recovered exactly.
- The script currently targets Windows Claude Desktop storage conventions.
- Internal metadata may change in later Claude Desktop releases.

## Recovery principle

Claude Desktop sidebar metadata contains a `cliSessionId` that points to a Claude Code transcript session. This utility recreates only that small registration record; it does not rewrite the original transcript.

## Disclaimer

Not affiliated with or endorsed by Anthropic. Use at your own risk and review the preview before restoring.

## License

MIT
