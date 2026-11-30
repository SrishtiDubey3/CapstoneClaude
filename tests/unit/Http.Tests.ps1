# Q4 - C2 HTTP helper: AC-003, AC-015, NFR-003, C-4 (GET only), C-5 (timeout); DR-2, DR-5, DR-11 regression
BeforeAll {
    . (Join-Path $PSScriptRoot '..\TestHelpers.ps1')
    Install-NetworkGuard
    function New-RawResponse {
        param([byte[]]$Bytes, [int]$StatusCode = 200)
        return [pscustomobject]@{ StatusCode = $StatusCode; RawContentStream = (New-Object IO.MemoryStream(, $Bytes)) }
    }
}

Describe 'Invoke-DocSyncHttp through a mocked Invoke-WebRequest' {
    It 'DR-11 regression: a timeout WebException is classified as timeout, not api_error' {
        Mock Invoke-WebRequest -ModuleName DocSync { throw ([System.Net.WebException]::new('synthetic timeout', [System.Net.WebExceptionStatus]::Timeout)) }
        $result = Invoke-DocSyncHttp -Uri 'https://example.invalid/x' -Headers @{} -TimeoutSec 7
        $result.Ok | Should -BeFalse
        $result.Category | Should -BeExactly 'timeout'
        $result.StatusCode | Should -BeNullOrEmpty
        $result.Detail | Should -BeNullOrEmpty
    }

    It 'maps a WebException without a response (name resolution) to network_error' {
        Mock Invoke-WebRequest -ModuleName DocSync { throw ([System.Net.WebException]::new('synthetic dns', [System.Net.WebExceptionStatus]::NameResolutionFailure)) }
        (Invoke-DocSyncHttp -Uri 'https://example.invalid/x' -Headers @{} -TimeoutSec 7).Category | Should -BeExactly 'network_error'
    }

    It 'DR-5: a bare InvalidOperationException (refused redirect) gives api_error with redirect_not_followed and no status' {
        Mock Invoke-WebRequest -ModuleName DocSync { throw ([System.InvalidOperationException]::new('synthetic redirect')) }
        $result = Invoke-DocSyncHttp -Uri 'https://example.invalid/x' -Headers @{} -TimeoutSec 7
        $result.Category | Should -BeExactly 'api_error'
        $result.Detail | Should -BeExactly 'redirect_not_followed'
        $result.StatusCode | Should -BeNullOrEmpty
    }

    It 'sends a read-only GET with -MaximumRedirection 0, the timeout and basic parsing (C-4, C-5)' {
        Mock Invoke-WebRequest -ModuleName DocSync { New-RawResponse -Bytes ([Text.Encoding]::UTF8.GetBytes('{"a":1}')) }
        $null = Invoke-DocSyncHttp -Uri 'https://example.invalid/x' -Headers @{ Accept = 'application/json' } -TimeoutSec 7
        Should -Invoke Invoke-WebRequest -ModuleName DocSync -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Get' -and $MaximumRedirection -eq 0 -and $TimeoutSec -eq 7 -and $UseBasicParsing -and $Uri -eq 'https://example.invalid/x'
        }
    }

    It 'decodes the body as UTF-8 (non-ASCII), tolerates a BOM and returns only Ok/StatusCode/Body' {
        $text = '{"name":"caf' + [char]0x00E9 + '"}'
        $script:Utf8Body = [byte[]](@(0xEF, 0xBB, 0xBF) + [Text.Encoding]::UTF8.GetBytes($text))
        Mock Invoke-WebRequest -ModuleName DocSync { New-RawResponse -Bytes $script:Utf8Body }
        $result = Invoke-DocSyncHttp -Uri 'https://example.invalid/x' -Headers @{} -TimeoutSec 7
        $result.Ok | Should -BeTrue
        $result.StatusCode | Should -Be 200
        $result.Body.name | Should -BeExactly ('caf' + [char]0x00E9)
        @($result.Keys | Sort-Object) | Should -Be @('Body', 'Ok', 'StatusCode')
    }

    It 'maps a non-JSON 2xx body to invalid_response' {
        Mock Invoke-WebRequest -ModuleName DocSync { New-RawResponse -Bytes ([Text.Encoding]::UTF8.GetBytes('<html>not json</html>')) }
        $result = Invoke-DocSyncHttp -Uri 'https://example.invalid/x' -Headers @{} -TimeoutSec 7
        $result.Category | Should -BeExactly 'invalid_response'
        $result.StatusCode | Should -Be 200
    }

    It 'never returns header values in a failure result' {
        Mock Invoke-WebRequest -ModuleName DocSync { throw ([System.Net.WebException]::new('synthetic', [System.Net.WebExceptionStatus]::ConnectFailure)) }
        $result = Invoke-DocSyncHttp -Uri 'https://example.invalid/x' -Headers @{ Authorization = ('Basic ' + 'FAKE#VALUE') } -TimeoutSec 7
        @($result.Keys | Sort-Object) | Should -Be @('Category', 'Detail', 'Ok', 'StatusCode')
        ($result | ConvertTo-Json -Compress) | Should -Not -Match 'FAKE#VALUE'
    }
}

Describe 'Get-DocSyncFailureCategory (pure; architecture C2 table)' {
    It 'status <StatusCode> / web status <WebStatus> / rate-limited <Limited> -> <Expected>' -TestCases @(
        @{ StatusCode = 401; WebStatus = $null; Limited = $false; Expected = 'authentication_failed' }
        @{ StatusCode = 403; WebStatus = $null; Limited = $false; Expected = 'authentication_failed' }
        @{ StatusCode = 403; WebStatus = $null; Limited = $true; Expected = 'rate_limited' }
        @{ StatusCode = 429; WebStatus = $null; Limited = $true; Expected = 'rate_limited' }
        @{ StatusCode = 404; WebStatus = $null; Limited = $false; Expected = 'not_found' }
        @{ StatusCode = 500; WebStatus = $null; Limited = $false; Expected = 'api_error' }
        @{ StatusCode = 418; WebStatus = $null; Limited = $false; Expected = 'api_error' }
        @{ StatusCode = $null; WebStatus = 'Timeout'; Limited = $false; Expected = 'timeout' }
        @{ StatusCode = $null; WebStatus = 'ConnectFailure'; Limited = $false; Expected = 'network_error' }
        @{ StatusCode = $null; WebStatus = 'TrustFailure'; Limited = $false; Expected = 'network_error' }
    ) {
        Get-DocSyncFailureCategory -StatusCode $StatusCode -WebExceptionStatus $WebStatus -IsRateLimited $Limited | Should -BeExactly $Expected
    }
}

Describe 'Test-DocSyncRateLimited (pure; DR-2)' {
    It '<Label> -> <Expected>' -TestCases @(
        @{ Label = '429 without headers'; Code = 429; Headers = @{}; Expected = $true }
        @{ Label = '403 with X-RateLimit-Remaining 0'; Code = 403; Headers = @{ 'X-RateLimit-Remaining' = '0' }; Expected = $true }
        @{ Label = '403 with Retry-After'; Code = 403; Headers = @{ 'Retry-After' = '60' }; Expected = $true }
        @{ Label = '403 with lower-case retry-after'; Code = 403; Headers = @{ 'retry-after' = '60' }; Expected = $true }
        @{ Label = 'plain 403'; Code = 403; Headers = @{}; Expected = $false }
        @{ Label = '403 with remaining 5'; Code = 403; Headers = @{ 'X-RateLimit-Remaining' = '5' }; Expected = $false }
        @{ Label = '500 with Retry-After'; Code = 500; Headers = @{ 'Retry-After' = '60' }; Expected = $false }
        @{ Label = 'no status'; Code = $null; Headers = @{}; Expected = $false }
    ) {
        Test-DocSyncRateLimited -StatusCode $Code -Headers $Headers | Should -Be $Expected
    }
}
