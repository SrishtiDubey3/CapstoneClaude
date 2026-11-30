# C10 CLI adapter: runs one synchronization, writes exactly one JSON summary to stdout and
# returns the exit code.
$ErrorActionPreference = 'Stop'

function Invoke-DocSyncCli {
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$ConfigPath)

    $result = New-DocSyncResult
    try {
        if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
            Write-DocSyncDiagnostic -Message 'config: no configuration path given (use -ConfigPath)'
            $result.ErrorFields = [string[]]@('configFile')
            $result.Outcome = 'config_invalid'
        }
        else {
            [void](Invoke-DocSync -ConfigPath $ConfigPath -Result $result)
        }
    }
    catch {
        # Sources keep whatever state they reached; a summary is still emitted.
        Write-DocSyncDiagnostic -Message ('run: unexpected_error (' + $_.Exception.GetType().FullName + ')')
        $result.Outcome = 'unexpected_error'
    }
    if ($null -eq $result.Outcome) { $result.Outcome = 'unexpected_error' }

    Write-DocSyncStdout -Text (ConvertTo-DocSyncSummaryJson -Result $result)
    return (Get-DocSyncExitCode -Outcome $result.Outcome)
}
