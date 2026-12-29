Set-StrictMode -Version Latest

$script:StonkIntervals = @(
    '1m', '2m', '5m', '15m', '30m', '60m', '90m',
    '1h', '1d', '5d', '1wk', '1mo', '3mo'
)

function Test-StonkSymbol {
    param([string]$Symbol)

    if ([string]::IsNullOrWhiteSpace($Symbol)) {
        return $false
    }
    if ($Symbol -match '[\s\?\&\/\\\#]') {
        return $false
    }
    if ($Symbol -match '\.\.' -or $Symbol -eq '.') {
        return $false
    }
    return $true
}

function ConvertTo-StonkUnixTime {
    param([Parameter(Mandatory)][datetime]$Value)

    $offset = if ($Value.Kind -eq [DateTimeKind]::Utc) {
        [DateTimeOffset]::new($Value, [TimeSpan]::Zero)
    }
    else {
        [DateTimeOffset]::new($Value)
    }
    $offset.ToUnixTimeSeconds()
}

function Resolve-StonkQuery {
    <#
    .SYNOPSIS
        Map CLI range switches onto a Yahoo chart interval and window.
    #>
    [CmdletBinding()]
    param(
        [string]$Interval = '15m',
        [switch]$Week,
        [switch]$Year,
        [switch]$YearToDate,
        [int]$Days = 0,
        [switch]$Extra,
        [datetime]$Now = (Get-Date)
    )

    $normalized = $Interval.ToLowerInvariant()
    if ($script:StonkIntervals -notcontains $normalized) {
        throw "Unknown interval '$Interval'. Use one of: $($script:StonkIntervals -join ', ')"
    }

    if ($Days -lt 0 -or ($PSBoundParameters.ContainsKey('Days') -and $Days -le 0)) {
        throw "Days must be a positive integer, got '$Days'"
    }

    $resolvedInterval = $normalized
    $start = $null
    $end = $null

    # Year wins over year-to-date, which wins over week. Same order as stonks.
    if ($Year) {
        $resolvedInterval = '5d'
        $end = $Now
        $start = $Now.AddYears(-1)
    }
    elseif ($YearToDate) {
        # Calendar 1 January. The Go AddDate expression does not land on that day.
        $resolvedInterval = '5d'
        $end = $Now
        $start = Get-Date -Year $Now.Year -Month 1 -Day 1 -Hour 0 -Minute 0 -Second 0 -Millisecond 0
    }
    elseif ($Week) {
        # The upstream help text says 1d. The program itself requests 1h bars.
        $resolvedInterval = '1h'
        $end = $Now
        $start = $Now.AddDays(-7)
    }

    if ($Days -gt 0) {
        $day = $Now.Date.AddDays(-1 * $Days)
        $start = $day
        $end = Get-Date -Year $day.Year -Month $day.Month -Day $day.Day -Hour 23 -Minute 59 -Second 59 -Millisecond 0
    }

    # Pre/post bars only apply to an unbounded intraday query.
    $useExtra = $false
    if ($null -eq $end -and $Extra) {
        $useExtra = $true
    }

    [pscustomobject]@{
        Interval = $resolvedInterval
        Start    = $start
        End      = $end
        Extra    = $useExtra
    }
}

function Get-YahooChartUri {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Symbol,
        [Parameter(Mandatory)][string]$Interval,
        [Nullable[datetime]]$Start,
        [Nullable[datetime]]$End,
        [bool]$Extra
    )

    if (-not (Test-StonkSymbol -Symbol $Symbol)) {
        throw "Invalid symbol '$Symbol'"
    }

    $pairs = [System.Collections.Generic.List[string]]::new()
    $pairs.Add(('interval={0}' -f [uri]::EscapeDataString($Interval)))
    $pairs.Add(('includePrePost={0}' -f $(if ($Extra) { 'true' } else { 'false' })))
    $pairs.Add('region=US')
    $pairs.Add('corsDomain=com.finance.yahoo')
    if ($null -ne $Start) {
        $pairs.Add(('period1={0}' -f (ConvertTo-StonkUnixTime -Value $Start)))
    }
    if ($null -ne $End) {
        $pairs.Add(('period2={0}' -f (ConvertTo-StonkUnixTime -Value $End)))
    }

    'https://query1.finance.yahoo.com/v8/finance/chart/{0}?{1}' -f @(
        [uri]::EscapeDataString($Symbol)
        ($pairs -join '&')
    )
}

function Get-StonkProperty {
    param($Object, [string]$Name)
    if ($null -eq $Object) {
        return $null
    }
    $property = $Object.PSObject.Properties[$Name]
    if ($null -eq $property) {
        return $null
    }
    $property.Value
}

function Get-YahooTimestampCount {
    param($Response)
    $result = Get-StonkProperty -Object (Get-StonkProperty -Object $Response -Name 'chart') -Name 'result'
    if ($null -eq $result) {
        return 0
    }
    $first = $result | Select-Object -First 1
    $timestamps = Get-StonkProperty -Object $first -Name 'timestamp'
    if ($null -eq $timestamps) {
        return 0
    }
    @($timestamps).Count
}

function Test-YahooChartError {
    param($Response)
    $chartError = Get-StonkProperty -Object (Get-StonkProperty -Object $Response -Name 'chart') -Name 'error'
    $null -ne $chartError
}

function Invoke-YahooChartRequest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Symbol,
        [Parameter(Mandatory)][string]$Interval,
        [Nullable[datetime]]$Start,
        [Nullable[datetime]]$End,
        [bool]$Extra
    )

    $uri = Get-YahooChartUri -Symbol $Symbol -Interval $Interval -Start $Start -End $End -Extra $Extra
    $headers = @{
        'User-Agent' = 'Mozilla/5.0 (compatible; PSStonks/1.0; +https://github.com/jorgeasaurus/PSStonks)'
    }
    try {
        Invoke-RestMethod -Uri $uri -Headers $headers -TimeoutSec 30
    }
    catch {
        throw "Yahoo Finance request failed for ${Symbol}: $($_.Exception.Message)"
    }
}

function ConvertFrom-YahooChart {
    <#
    .SYNOPSIS
        Turn a Yahoo v8 chart payload into the bars and change figures the renderer uses.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Symbol,
        [Parameter(Mandatory)]$Response,
        [string]$Interval = '15m',
        [Nullable[datetime]]$End
    )

    $symbol = $Symbol.ToUpperInvariant()
    $chartNode = Get-StonkProperty -Object $Response -Name 'chart'
    if ($null -eq $chartNode) {
        throw "Yahoo Finance returned no chart data for $symbol"
    }

    $apiError = Get-StonkProperty -Object $chartNode -Name 'error'
    if ($null -ne $apiError) {
        $description = Get-StonkProperty -Object $apiError -Name 'description'
        if ([string]::IsNullOrWhiteSpace([string]$description)) {
            $description = Get-StonkProperty -Object $apiError -Name 'code'
        }
        if ([string]::IsNullOrWhiteSpace([string]$description)) {
            $description = 'unknown error'
        }
        throw "Yahoo Finance error for ${symbol}: $description"
    }

    $result = Get-StonkProperty -Object $chartNode -Name 'result'
    $first = $null
    if ($null -ne $result) {
        $first = $result | Select-Object -First 1
    }
    $timestamps = Get-StonkProperty -Object $first -Name 'timestamp'
    $indicators = Get-StonkProperty -Object $first -Name 'indicators'
    $quoteNode = Get-StonkProperty -Object $indicators -Name 'quote'
    $quote = $null
    if ($null -ne $quoteNode) {
        $quote = $quoteNode | Select-Object -First 1
    }

    if ($null -eq $timestamps -or $null -eq $quote) {
        throw "No bars were found for this time period for $symbol"
    }

    $closes = @(Get-StonkProperty -Object $quote -Name 'close')
    $highs = @(Get-StonkProperty -Object $quote -Name 'high')
    $lows = @(Get-StonkProperty -Object $quote -Name 'low')
    $times = @($timestamps)

    $endUnix = $null
    if ($null -ne $End) {
        $endUnix = ConvertTo-StonkUnixTime -Value $End
    }

    $bars = [System.Collections.Generic.List[object]]::new()
    $high = $null
    $low = $null

    for ($i = 0; $i -lt $times.Count; $i++) {
        $stamp = $times[$i]
        if ($null -eq $stamp) {
            continue
        }
        if ($null -ne $endUnix -and [long]$stamp -gt $endUnix) {
            break
        }

        $close = $null
        if ($i -lt $closes.Count) {
            $close = $closes[$i]
        }
        if ($null -eq $close) {
            continue
        }
        $closeValue = [double]$close
        if ($closeValue -eq 0) {
            continue
        }

        $barHigh = $closeValue
        $barLow = $closeValue
        if ($i -lt $highs.Count -and $null -ne $highs[$i]) {
            $barHigh = [double]$highs[$i]
        }
        if ($i -lt $lows.Count -and $null -ne $lows[$i]) {
            $barLow = [double]$lows[$i]
        }
        if ($null -eq $high -or $barHigh -gt $high) {
            $high = $barHigh
        }
        if ($null -eq $low -or $barLow -lt $low) {
            $low = $barLow
        }

        $bars.Add([pscustomobject]@{
            Timestamp = [DateTimeOffset]::FromUnixTimeSeconds([long]$stamp).UtcDateTime
            Close     = $closeValue
        })
    }

    if ($bars.Count -eq 0) {
        throw "No bars were found for this time period for $symbol"
    }

    $meta = Get-StonkProperty -Object $first -Name 'meta'
    $previous = Get-StonkProperty -Object $meta -Name 'chartPreviousClose'
    $prev = 0.0
    if ($null -ne $previous) {
        $prev = [double]$previous
    }
    $last = $bars[$bars.Count - 1].Close
    $changeValue = 0.0
    $change = 0.0
    if ($prev -ne 0) {
        $changeValue = $last - $prev
        $change = ($changeValue / $prev) * 100
    }

    [pscustomobject]@{
        Ticker    = $symbol
        Exchange  = [string](Get-StonkProperty -Object $meta -Name 'exchangeName')
        Currency  = [string](Get-StonkProperty -Object $meta -Name 'currency')
        Interval  = $Interval
        High      = [double]$high
        Low       = [double]$low
        Close     = [double]$last
        Prev      = $prev
        Change    = $change
        ChangeVal = $changeValue
        Bars      = @($bars)
    }
}

function Get-YahooChart {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Symbol,
        [string]$Interval = '15m',
        [Nullable[datetime]]$Start,
        [Nullable[datetime]]$End,
        [bool]$Extra
    )

    $symbol = $Symbol.ToUpperInvariant()
    $usedInterval = $Interval
    $response = Invoke-YahooChartRequest -Symbol $symbol -Interval $Interval -Start $Start -End $End -Extra $Extra

    # Intraday 15m history is often empty for thin symbols. stonks retries at 5m, then daily.
    if ($Interval -eq '15m' -and -not (Test-YahooChartError $response) -and (Get-YahooTimestampCount $response) -lt 7) {
        $usedInterval = '5m'
        $response = Invoke-YahooChartRequest -Symbol $symbol -Interval '5m' -Start $Start -End $End -Extra $Extra
        if ($null -eq $Start -and $null -eq $End -and -not (Test-YahooChartError $response) -and (Get-YahooTimestampCount $response) -lt 2) {
            $usedInterval = '1d'
            $Start = (Get-Date).AddDays(-28)
            $End = Get-Date
            $response = Invoke-YahooChartRequest -Symbol $symbol -Interval '1d' -Start $Start -End $End -Extra $false
        }
    }

    ConvertFrom-YahooChart -Symbol $symbol -Response $response -Interval $usedInterval -End $End
}
