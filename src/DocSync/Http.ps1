# C2 HTTP helper: the single mock seam. Sends one read-only GET, decodes the body as UTF-8
# JSON, and maps every HTTP or network failure to a sanitized category. This is the only
# place Invoke-WebRequest is called. Header values are compared, never returned or emitted.
$ErrorActionPreference = 'Stop'

# Pure: true for HTTP 429, or HTTP 403 with X-RateLimit-Remaining = 0 or any Retry-After.
function Test-DocSyncRateLimited {
    [CmdletBinding()]
    param(
        [AllowNull()][object]$StatusCode,
        [AllowNull()][System.Collections.IDictionary]$Headers
    )
    if ($null -eq $StatusCode) { return $false }
    $code = [int]$StatusCode
    if ($code -eq 429) { return $true }
    if ($code -ne 403 -or $null -eq $Headers) { return $false }
    foreach ($key in @($Headers.Keys)) {
        $value = $Headers[$key]
        if ($null -eq $value) { continue }
        if ([string]$key -eq 'Retry-After') { return $true }
        if ([string]$key -eq 'X-RateLimit-Remaining' -and ([string]$value).Trim() -eq '0') { return $true }
    }
    return $false
}

# Pure: maps plain status values to one of the sanitized categories (architecture C2 table).
function Get-DocSyncFailureCategory {
    [CmdletBinding()]
    param(
        [AllowNull()][Nullable[int]]$StatusCode = $null,
        [AllowNull()][AllowEmptyString()][string]$WebExceptionStatus = $null,
        [bool]$IsRateLimited = $false
    )
    if ($IsRateLimited) { return 'rate_limited' }
    if ($null -ne $StatusCode) {
        if ($StatusCode -eq 401 -or $StatusCode -eq 403) { return 'authentication_failed' }
        if ($StatusCode -eq 404) { return 'not_found' }
        return 'api_error'
    }
    if ($WebExceptionStatus -ceq 'Timeout') { return 'timeout' }
    if (-not [string]::IsNullOrEmpty($WebExceptionStatus)) { return 'network_error' }
    return 'api_error'
}

function Invoke-DocSyncHttp {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Uri,
        [Parameter(Mandatory = $true)][hashtable]$Headers,
        [Parameter(Mandatory = $true)][ValidateRange(1, 300)][int]$TimeoutSec
    )
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    # DR-11: WebException derives from InvalidOperationException, so the typed WebException
    # handler must come first. The InvalidOperationException handler then only sees the
    # non-WebException case (a refused 3xx under -MaximumRedirection 0).
    try {
        $response = Invoke-WebRequest -Uri $Uri -UseBasicParsing -Method Get -TimeoutSec $TimeoutSec -MaximumRedirection 0 -Headers $Headers -UserAgent 'DocSync'
    }
    catch [System.Net.WebException] {
        $webException = $_.Exception
        if ($null -ne $webException.Response) {
            $statusCode = [int]$webException.Response.StatusCode
            $rateLimitHeaders = @{}
            foreach ($headerName in @('X-RateLimit-Remaining', 'Retry-After')) {
                $headerValue = $webException.Response.Headers[$headerName]
                if ($null -ne $headerValue) { $rateLimitHeaders[$headerName] = $headerValue }
            }
            $isRateLimited = Test-DocSyncRateLimited -StatusCode $statusCode -Headers $rateLimitHeaders
            $category = Get-DocSyncFailureCategory -StatusCode $statusCode -IsRateLimited $isRateLimited
            return @{ Ok = $false; StatusCode = $statusCode; Category = $category; Detail = $null }
        }
        $category = Get-DocSyncFailureCategory -WebExceptionStatus ([string]$webException.Status) -IsRateLimited $false
        return @{ Ok = $false; StatusCode = $null; Category = $category; Detail = $null }
    }
    catch [System.InvalidOperationException] {
        return @{ Ok = $false; StatusCode = $null; Category = 'api_error'; Detail = 'redirect_not_followed' }
    }

    $statusCode = [int]$response.StatusCode
    try {
        $bytes = $response.RawContentStream.ToArray()
        $text = (New-Object System.Text.UTF8Encoding($false)).GetString($bytes).TrimStart([char]0xFEFF)
        $body = ConvertFrom-Json -InputObject $text
    }
    catch {
        return @{ Ok = $false; StatusCode = $statusCode; Category = 'invalid_response'; Detail = $null }
    }
    return @{ Ok = $true; StatusCode = $statusCode; Body = $body }
}
