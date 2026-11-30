# DocSync entry script. Runs one synchronization and exits with the DocSync exit code.
# Usage:
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File src\Sync-Documentation.ps1 -ConfigPath docsync.config.json
# -ConfigPath is deliberately not Mandatory, so a missing value never prompts interactively.
param([string]$ConfigPath)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path -Path $PSScriptRoot -ChildPath 'DocSync\DocSync.psm1') -Force
exit (Invoke-DocSyncCli -ConfigPath $ConfigPath)
