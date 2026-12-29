BeforeAll {
    $manifest = Join-Path $PSScriptRoot '..' 'PSStonks.psd1'
    Import-Module $manifest -Force

    function script:New-YahooResponse {
    param(
        [double[]]$Close,
        [double]$Previous = 100,
        [long]$Start = 1767366240,
        [int]$Step = 900,
        [double[]]$High,
        [double[]]$Low
    )

    $timestamps = for ($i = 0; $i -lt $Close.Count; $i++) { $Start + ($i * $Step) }
    if (-not $High) {
        $High = foreach ($price in $Close) {
            if ($null -eq $price) { $null } else { $price + 1 }
        }
    }
    if (-not $Low) {
        $Low = foreach ($price in $Close) {
            if ($null -eq $price) { $null } else { $price - 1 }
        }
    }

    [pscustomobject]@{
        chart = [pscustomobject]@{
            result = @(
                [pscustomobject]@{
                    meta = [pscustomobject]@{
                        currency           = 'USD'
                        symbol             = 'AMD'
                        exchangeName       = 'NMS'
                        chartPreviousClose = $Previous
                    }
                    timestamp  = @($timestamps)
                    indicators = [pscustomobject]@{
                        quote = @(
                            [pscustomobject]@{
                                open   = @($Close)
                                high   = @($High)
                                low    = @($Low)
                                close  = @($Close)
                                volume = @(foreach ($price in $Close) { 1000 })
                            }
                        )
                    }
                }
            )
            error = $null
        }
    }
}

    function script:Get-PlainChart {
        param([string]$Text)
        $Text -replace "`e\[[0-9;]*m", ''
    }
}

Describe 'Resolve-StonkQuery' {
    BeforeAll {
        $script:Now = Get-Date -Year 2026 -Month 6 -Day 15 -Hour 15 -Minute 30 -Second 0
    }

    It 'defaults to a 15 minute intraday query' {
        InModuleScope PSStonks -Parameters @{ Now = $script:Now } {
            param($Now)
            $query = Resolve-StonkQuery -Now $Now
            $query.Interval | Should -Be '15m'
            $query.Start | Should -BeNullOrEmpty
            $query.End | Should -BeNullOrEmpty
            $query.Extra | Should -BeFalse
        }
    }

    It 'keeps pre and post market only when the window is open' {
        InModuleScope PSStonks -Parameters @{ Now = $script:Now } {
            param($Now)
            (Resolve-StonkQuery -Now $Now -Extra).Extra | Should -BeTrue
            (Resolve-StonkQuery -Now $Now -Week -Extra).Extra | Should -BeFalse
        }
    }

    It 'uses 1 hour bars for the last week' {
        InModuleScope PSStonks -Parameters @{ Now = $script:Now } {
            param($Now)
            $query = Resolve-StonkQuery -Now $Now -Week -Interval '15m'
            $query.Interval | Should -Be '1h'
            $query.Start.ToString('yyyy-MM-dd HH:mm') | Should -Be $Now.AddDays(-7).ToString('yyyy-MM-dd HH:mm')
            $query.End.ToString('yyyy-MM-dd HH:mm') | Should -Be $Now.ToString('yyyy-MM-dd HH:mm')
        }
    }

    It 'uses 5 day bars for the last year and lets that beat week' {
        InModuleScope PSStonks -Parameters @{ Now = $script:Now } {
            param($Now)
            $query = Resolve-StonkQuery -Now $Now -Year -Week
            $query.Interval | Should -Be '5d'
            $query.Start.ToString('yyyy-MM-dd') | Should -Be '2025-06-15'
        }
    }

    It 'starts year to date on 1 January' {
        InModuleScope PSStonks -Parameters @{ Now = $script:Now } {
            param($Now)
            $query = Resolve-StonkQuery -Now $Now -YearToDate
            $query.Interval | Should -Be '5d'
            $query.Start.ToString('yyyy-MM-dd HH:mm') | Should -Be '2026-01-01 00:00'
        }
    }

    It 'selects the calendar day N days ago without changing the interval' {
        InModuleScope PSStonks -Parameters @{ Now = $script:Now } {
            param($Now)
            $query = Resolve-StonkQuery -Now $Now -Days 4 -Year
            $query.Interval | Should -Be '5d'
            $query.Start.ToString('yyyy-MM-dd HH:mm:ss') | Should -Be '2026-06-11 00:00:00'
            $query.End.ToString('yyyy-MM-dd HH:mm:ss') | Should -Be '2026-06-11 23:59:59'
        }
    }

    It 'rejects non-positive Days values' {
        InModuleScope PSStonks -Parameters @{ Now = $script:Now } {
            param($Now)
            { Resolve-StonkQuery -Now $Now -Days 0 } | Should -Throw -ExpectedMessage '*positive integer*'
            { Resolve-StonkQuery -Now $Now -Days -3 } | Should -Throw -ExpectedMessage '*positive integer*'
        }
    }

    It 'rejects an unknown interval' {
        InModuleScope PSStonks {
            { Resolve-StonkQuery -Interval '10m' } | Should -Throw -ExpectedMessage '*Unknown interval*'
        }
    }
}

Describe 'Get-YahooChartUri' {
    It 'builds the Yahoo v8 chart URL' {
        InModuleScope PSStonks {
            $uri = Get-YahooChartUri -Symbol 'amd' -Interval '15m' -Extra $false
            $uri | Should -Be 'https://query1.finance.yahoo.com/v8/finance/chart/amd?interval=15m&includePrePost=false&region=US&corsDomain=com.finance.yahoo'
        }
    }

    It 'escapes the symbol and adds the window' {
        InModuleScope PSStonks {
            $start = [datetime]::new(2026, 1, 2, 15, 0, 0, [DateTimeKind]::Utc)
            $uri = Get-YahooChartUri -Symbol '^GSPC' -Interval '1d' -Start $start -Extra $true
            $uri | Should -Match 'chart/%5EGSPC\?'
            $uri | Should -Match 'includePrePost=true'
            $expected = [DateTimeOffset]::new($start, [TimeSpan]::Zero).ToUnixTimeSeconds()
            $uri | Should -Match "period1=$expected"
        }
    }
}

Describe 'ConvertFrom-YahooChart' {
    It 'reads a Yahoo chart payload into price, change, and bars' {
        $json = @'
{"chart":{"result":[{"meta":{"currency":"USD","symbol":"AMD","exchangeName":"NMS","chartPreviousClose":100.0},"timestamp":[1767366240,1767367140],"indicators":{"quote":[{"open":[100.0,110.0],"high":[101.0,111.0],"low":[99.0,109.0],"close":[100.0,110.0],"volume":[1,1]}]}}],"error":null}}
'@
        InModuleScope PSStonks -Parameters @{ Json = $json } {
            param($Json)
            $chart = ConvertFrom-YahooChart -Symbol 'amd' -Response ($Json | ConvertFrom-Json) -Interval '15m'
            $chart.Ticker | Should -Be 'AMD'
            $chart.Exchange | Should -Be 'NMS'
            $chart.Currency | Should -Be 'USD'
            $chart.Close | Should -Be 110
            $chart.High | Should -Be 111
            $chart.Low | Should -Be 99
            '{0:F2}' -f $chart.Change | Should -Be '10.00'
            '{0:F2}' -f $chart.ChangeVal | Should -Be '10.00'
            $chart.Prev | Should -Be 100
            @($chart.Bars).Count | Should -Be 2
        }
    }

    It 'skips null and zero closes when measuring high and low' {
        $response = [pscustomobject]@{
            chart = [pscustomobject]@{
                result = @(
                    [pscustomobject]@{
                        meta = [pscustomobject]@{
                            currency           = 'USD'
                            exchangeName       = 'NMS'
                            chartPreviousClose = 100
                        }
                        timestamp  = @(1000, 2000, 3000, 4000)
                        indicators = [pscustomobject]@{
                            quote = @(
                                [pscustomobject]@{
                                    close = @(10, 0, $null, 12)
                                    high  = @(11, 99, 50, 13)
                                    low   = @(9, 1, 40, 8)
                                }
                            )
                        }
                    }
                )
                error = $null
            }
        }
        InModuleScope PSStonks -Parameters @{ Response = $response } {
            param($Response)
            $chart = ConvertFrom-YahooChart -Symbol 'AMD' -Response $Response -Interval '1d'
            @($chart.Bars).Count | Should -Be 2
            $chart.Close | Should -Be 12
            $chart.High | Should -Be 13
            $chart.Low | Should -Be 8
        }
    }

    It 'drops bars after the requested end' {
        $response = New-YahooResponse -Close @(10, 11, 12, 13) -Start 1000 -Step 1000
        $end = [DateTimeOffset]::FromUnixTimeSeconds(2500).UtcDateTime
        InModuleScope PSStonks -Parameters @{ Response = $response; End = $end } {
            param($Response, $End)
            $chart = ConvertFrom-YahooChart -Symbol 'AMD' -Response $Response -Interval '15m' -End $End
            @($chart.Bars).Count | Should -Be 2
            $chart.Close | Should -Be 11
        }
    }

    It 'reports a Yahoo error description' {
        $response = [pscustomobject]@{
            chart = [pscustomobject]@{
                result = $null
                error  = [pscustomobject]@{ code = 'Not Found'; description = 'No data found, symbol may be delisted' }
            }
        }
        InModuleScope PSStonks -Parameters @{ Response = $response } {
            param($Response)
            { ConvertFrom-YahooChart -Symbol 'NOPE' -Response $Response } | Should -Throw -ExpectedMessage '*No data found, symbol may be delisted*'
        }
    }

    It 'fails when no bars survive' {
        $response = New-YahooResponse -Close @(0, 0) -High @(1, 1) -Low @(0, 0)
        InModuleScope PSStonks -Parameters @{ Response = $response } {
            param($Response)
            { ConvertFrom-YahooChart -Symbol 'AMD' -Response $Response } | Should -Throw -ExpectedMessage '*No bars were found for this time period for AMD*'
        }
    }

    It 'sets both Change and ChangeVal to zero when chartPreviousClose is zero' {
        $response = New-YahooResponse -Close @(42.5, 45.0) -Previous 0
        InModuleScope PSStonks -Parameters @{ Response = $response } {
            param($Response)
            $chart = ConvertFrom-YahooChart -Symbol 'AMD' -Response $Response -Interval '15m'
            $chart.Prev | Should -Be 0
            $chart.Change | Should -Be 0
            $chart.ChangeVal | Should -Be 0
        }
    }
}

Describe 'Get-YahooChart fallback' {
    It 'retries a thin 15 minute response at 5 minutes and then daily' {
        $thin = New-YahooResponse -Close @(1, 2, 3)
        $thinner = New-YahooResponse -Close @(4)
        $daily = New-YahooResponse -Close @(10, 11, 12, 13, 14, 15, 16, 17, 18, 19)
        InModuleScope PSStonks -Parameters @{ Thin = $thin; Thinner = $thinner; Daily = $daily } {
            param($Thin, $Thinner, $Daily)
            $script:Calls = [System.Collections.Generic.List[string]]::new()
            Mock Invoke-RestMethod {
                $script:Calls.Add([string]$Uri)
                if ($Uri -match 'interval=15m') { return $Thin }
                if ($Uri -match 'interval=5m') { return $Thinner }
                return $Daily
            }
            $chart = Get-YahooChart -Symbol 'zzz' -Interval '15m'
            @($script:Calls).Count | Should -Be 3
            $script:Calls[2] | Should -Match 'interval=1d'
            $chart.Interval | Should -Be '1d'
            @($chart.Bars).Count | Should -Be 10
            $chart.Ticker | Should -Be 'ZZZ'
        }
    }

    It 'preserves Extra on 5 minute retry' {
        $thin = New-YahooResponse -Close @(1, 2, 3)
        $fiveMin = New-YahooResponse -Close @(1, 2, 3, 4, 5, 6, 7, 8)
        InModuleScope PSStonks -Parameters @{ Thin = $thin; FiveMin = $fiveMin } {
            param($Thin, $FiveMin)
            $script:Calls = [System.Collections.Generic.List[string]]::new()
            Mock Invoke-RestMethod {
                $script:Calls.Add([string]$Uri)
                if ($Uri -match 'interval=15m') { return $Thin }
                return $FiveMin
            }
            $chart = Get-YahooChart -Symbol 'AMD' -Interval '15m' -Extra $true
            @($script:Calls).Count | Should -Be 2
            $script:Calls[1] | Should -Match 'interval=5m'
            $script:Calls[1] | Should -Match 'includePrePost=true'
            $chart.Interval | Should -Be '5m'
        }
    }

    It 'does not overwrite an explicit Start/End window with 28 days on empty response' {
        $empty = [pscustomobject]@{
            chart = [pscustomobject]@{
                result = @(
                    [pscustomobject]@{
                        meta       = [pscustomobject]@{ currency = 'USD'; symbol = 'AMD'; exchangeName = 'NMS'; chartPreviousClose = 100 }
                        timestamp  = @()
                        indicators = [pscustomobject]@{ quote = @([pscustomobject]@{ close = @(); high = @(); low = @() }) }
                    }
                )
                error  = $null
            }
        }
        $start = [datetime]::new(2026, 6, 13, 0, 0, 0, [DateTimeKind]::Utc)
        $end = [datetime]::new(2026, 6, 13, 23, 59, 59, [DateTimeKind]::Utc)
        InModuleScope PSStonks -Parameters @{ Empty = $empty; Start = $start; End = $end } {
            param($Empty, $Start, $End)
            $script:Calls = [System.Collections.Generic.List[string]]::new()
            Mock Invoke-RestMethod {
                $script:Calls.Add([string]$Uri)
                $Empty
            }
            { Get-YahooChart -Symbol 'AMD' -Interval '15m' -Start $Start -End $End -Extra $false } |
                Should -Throw -ExpectedMessage '*No bars were found*'
            @($script:Calls).Count | Should -Be 2
            $script:Calls[0] | Should -Match 'interval=15m'
            $script:Calls[1] | Should -Match 'interval=5m'
        }
    }

    It 'does not retry when 15 minute data is already usable' {
        $enough = New-YahooResponse -Close @(10, 11, 12, 13, 14, 15, 16, 17)
        InModuleScope PSStonks -Parameters @{ Enough = $enough } {
            param($Enough)
            $script:Calls = [System.Collections.Generic.List[string]]::new()
            Mock Invoke-RestMethod {
                $script:Calls.Add([string]$Uri)
                $Enough
            }
            $chart = Get-YahooChart -Symbol 'AMD' -Interval '15m'
            @($script:Calls).Count | Should -Be 1
            $chart.Interval | Should -Be '15m'
        }
    }
}

Describe 'Format-StonkChart' {
    BeforeAll {
        $script:Zone = [TimeZoneInfo]::Utc
        $script:Rising = [pscustomobject]@{
            Ticker    = 'AMD'
            Exchange  = 'NMS'
            Currency  = 'USD'
            High      = 12.0
            Low       = 10.0
            Close     = 12.0
            Prev      = 10.0
            Change    = 20.0
            ChangeVal = 2.0
            Bars      = @(
                [pscustomobject]@{ Timestamp = [datetime]::new(2026, 1, 2, 15, 4, 0, [DateTimeKind]::Utc); Close = 10.0 }
                [pscustomobject]@{ Timestamp = [datetime]::new(2026, 1, 2, 15, 19, 0, [DateTimeKind]::Utc); Close = 11.0 }
                [pscustomobject]@{ Timestamp = [datetime]::new(2026, 1, 2, 15, 34, 0, [DateTimeKind]::Utc); Close = 12.0 }
            )
        }
        $script:Falling = [pscustomobject]@{
            Ticker    = 'AMD'
            Exchange  = 'NMS'
            Currency  = 'USD'
            High      = 20.0
            Low       = 10.0
            Close     = 10.0
            Prev      = 20.0
            Change    = -50.0
            ChangeVal = -10.0
            Bars      = @(
                [pscustomobject]@{ Timestamp = [datetime]::new(2026, 1, 2, 15, 4, 0, [DateTimeKind]::Utc); Close = 20.0 }
                [pscustomobject]@{ Timestamp = [datetime]::new(2026, 1, 2, 16, 4, 0, [DateTimeKind]::Utc); Close = 15.0 }
                [pscustomobject]@{ Timestamp = [datetime]::new(2026, 1, 2, 17, 4, 0, [DateTimeKind]::Utc); Close = 10.0 }
            )
        }
    }

    It 'draws a green rising line with shade, grid, and a last-close marker' {
        InModuleScope PSStonks -Parameters @{ Chart = $script:Rising; Zone = $script:Zone } {
            param($Chart, $Zone)
            $theme = Get-StonkTheme -Name 'line'
            $text = Format-StonkChart -Chart $Chart -Width 72 -Height 8 -Theme $theme -TimeZone $Zone
            $text | Should -Match '\[92m'
            $text | Should -Match '\[90m'
            $text | Should -Not -Match '\[91m'
            $plain = $text -replace "`e\[[0-9;]*m", ''
            $plain | Should -Match '[┌┐└┘─│]'
            $plain | Should -Match '░'
            $plain | Should -Match '·'
            $plain | Should -Match '●'
            $plain | Should -Match 'AMD'
            $plain | Should -Match '12\.00 USD \(20\.00% \| 2\.00\)'
            $plain | Should -Match 'Prev: 10\.00'
            $plain | Should -Match 'NMS'
            $plain | Should -Match 'Fri 02/01/2026 15:34'
            $plain | Should -Match '3\.04pm'
            $plot = @($plain -split "`n" | Where-Object { $_ -match '│' })
            $plot[0] | Should -Match '12\.00'
            $plot[-1] | Should -Match '10\.00'
            $lines = @($plain -split "`n" | Where-Object { $_ -ne '' })
            @($lines | ForEach-Object { $_.Length } | Select-Object -Unique).Count | Should -Be 1
            $plot.Count | Should -Be 8
        }
    }

    It 'draws a red falling chart and fits the axis to closes rather than wicks' {
        $wicked = [pscustomobject]@{
            Ticker = 'AMD'; Exchange = 'NMS'; Currency = 'USD'
            High = 500.0; Low = 1.0; Close = 10.0; Prev = 20.0; Change = -50.0; ChangeVal = -10.0
            Bars = $script:Falling.Bars
        }
        InModuleScope PSStonks -Parameters @{ Chart = $wicked; Zone = $script:Zone } {
            param($Chart, $Zone)
            $text = Format-StonkChart -Chart $Chart -Width 40 -Height 6 -Theme (Get-StonkTheme -Name 'line') -TimeZone $Zone
            $text | Should -Match '\[91m'
            $text | Should -Match '\[90m░'
            $text | Should -Not -Match '\[92m'
            $plain = $text -replace "`e\[[0-9;]*m", ''
            $plain | Should -Match '-50\.00%'
            $plain | Should -Not -Match '500\.00'
            $plot = @($plain -split "`n" | Where-Object { $_ -match '│' })
            $plot[0] | Should -Match '20\.00'
            $plot[-1] | Should -Match '10\.00'
        }
    }

    It 'draws ascii and braille themes and rejects anything else' {
        InModuleScope PSStonks -Parameters @{ Chart = $script:Rising; Zone = $script:Zone } {
            param($Chart, $Zone)
            $ascii = Format-StonkChart -Chart $Chart -Width 40 -Height 6 -Theme (Get-StonkTheme -Name 'ascii') -TimeZone $Zone
            $ascii | Should -Not -Match "`e\["
            $ascii | Should -Not -Match '[┏━┓┃┣┫│┗┛┌┐└┘─░●·]'
            $ascii | Should -Match '\+[-]+\+'
            $ascii | Should -Match '\*'
            $ascii | Should -Match '\.'
            $ascii | Should -Match '[+|]'
            $braille = Format-StonkChart -Chart $Chart -Width 40 -Height 6 -Theme (Get-StonkTheme -Name 'BRAILLE') -TimeZone $Zone
            $braille | Should -Match '[\u2800-\u28FF]'
            $braille | Should -Not -Match '░'
            { Get-StonkTheme -Name 'candle' } | Should -Throw -ExpectedMessage '*Unknown theme*'
        }
    }

    It 'renders narrow charts with long tickers without throwing ArgumentOutOfRangeException' {
        $longTicker = $script:Rising.PSObject.Copy()
        $longTicker.Ticker = 'AAPL260116C00200000'
        InModuleScope PSStonks -Parameters @{ Chart = $longTicker; Zone = $script:Zone } {
            param($Chart, $Zone)
            $theme = Get-StonkTheme -Name 'line'
            { Format-StonkChart -Chart $Chart -Width 10 -Height 4 -Theme $theme -TimeZone $Zone } | Should -Not -Throw
            $rendered = Format-StonkChart -Chart $Chart -Width 10 -Height 4 -Theme $theme -TimeZone $Zone
            $plain = $rendered -replace "`e\[[0-9;]*m", ''
            $lines = @($plain -split "`n" | Where-Object { $_ -ne '' })
            @($lines | ForEach-Object { $_.Length } | Select-Object -Unique).Count | Should -Be 1
        }
    }

    It 'suppresses ANSI escapes when NO_COLOR or PSStyle PlainText is set' {
        $prevNoColor = $env:NO_COLOR
        $prevRendering = $PSStyle.OutputRendering
        try {
            $env:NO_COLOR = '1'
            InModuleScope PSStonks -Parameters @{ Chart = $script:Rising; Zone = $script:Zone } {
                param($Chart, $Zone)
                $text = Format-StonkChart -Chart $Chart -Width 30 -Height 4 -Theme (Get-StonkTheme -Name 'line') -TimeZone $Zone
                $text | Should -Not -Match "`e\["
            }

            Remove-Item Env:NO_COLOR -ErrorAction SilentlyContinue
            $PSStyle.OutputRendering = 'PlainText'
            InModuleScope PSStonks -Parameters @{ Chart = $script:Rising; Zone = $script:Zone } {
                param($Chart, $Zone)
                $text = Format-StonkChart -Chart $Chart -Width 30 -Height 4 -Theme (Get-StonkTheme -Name 'line') -TimeZone $Zone
                $text | Should -Not -Match "`e\["
            }
        }
        finally {
            $PSStyle.OutputRendering = $prevRendering
            if ($null -eq $prevNoColor) {
                Remove-Item Env:NO_COLOR -ErrorAction SilentlyContinue
            }
            else {
                $env:NO_COLOR = $prevNoColor
            }
        }
    }

    It 'emits ANSI color codes only on transitions rather than every cell' {
        InModuleScope PSStonks -Parameters @{ Chart = $script:Rising; Zone = $script:Zone } {
            param($Chart, $Zone)
            $text = Format-StonkChart -Chart $Chart -Width 60 -Height 6 -Theme (Get-StonkTheme -Name 'line') -TimeZone $Zone
            $plotLines = @($text -split "`n" | Where-Object { $_ -match '│' })
            $maxEscapes = 0
            foreach ($line in $plotLines) {
                $count = ([regex]::Matches($line, "`e\[[0-9;]*m")).Count
                if ($count -gt $maxEscapes) { $maxEscapes = $count }
            }
            $maxEscapes | Should -BeLessThan 15
        }
    }

    It 'labels ranges longer than a day with the calendar date' {
        $chart = [pscustomobject]@{
            Ticker = 'AMD'; Exchange = 'NMS'; Currency = 'USD'
            High = 12.0; Low = 10.0; Close = 12.0; Prev = 10.0; Change = 20.0; ChangeVal = 2.0
            Bars = @(
                [pscustomobject]@{ Timestamp = [datetime]::new(2026, 1, 2, 0, 0, 0, [DateTimeKind]::Utc); Close = 10.0 }
                [pscustomobject]@{ Timestamp = [datetime]::new(2026, 2, 2, 0, 0, 0, [DateTimeKind]::Utc); Close = 12.0 }
            )
        }
        InModuleScope PSStonks -Parameters @{ Chart = $chart; Zone = $script:Zone } {
            param($Chart, $Zone)
            $text = Format-StonkChart -Chart $Chart -Width 40 -Height 4 -Theme (Get-StonkTheme -Name 'line') -TimeZone $Zone
            $plain = $text -replace "`e\[[0-9;]*m", ''
            $plain | Should -Match '2 Jan'
            $plain | Should -Match '2 Feb'
        }
    }

    It 'fits a long series into the plot width' {
        $bars = for ($i = 0; $i -lt 100; $i++) {
            [pscustomobject]@{
                Timestamp = [datetime]::new(2026, 1, 1, 0, 0, 0, [DateTimeKind]::Utc).AddHours($i)
                Close     = [double]($i + 1)
            }
        }
        $long = [pscustomobject]@{
            Ticker = 'AMD'; Exchange = 'NMS'; Currency = 'USD'
            High = 1000.0; Low = 0.0; Close = 100.0; Prev = 1.0; Change = 1.0; ChangeVal = 1.0
            Bars = $bars
        }
        InModuleScope PSStonks -Parameters @{ Long = $long; Zone = $script:Zone } {
            param($Long, $Zone)
            $text = Format-StonkChart -Chart $Long -Width 30 -Height 6 -Theme (Get-StonkTheme -Name 'line') -TimeZone $Zone
            $plain = $text -replace "`e\[[0-9;]*m", ''
            $plain | Should -Match '●'
            $plain | Should -Not -Match '1000\.00'
            $plot = @($plain -split "`n" | Where-Object { $_ -match '│' })
            $plot[0] | Should -Match '100\.00'
            $plot[-1] | Should -Match '1\.00'
        }
    }

    It 'places two charts side by side' {
        InModuleScope PSStonks -Parameters @{ Chart = $script:Rising; Zone = $script:Zone } {
            param($Chart, $Zone)
            $theme = Get-StonkTheme -Name 'line'
            $left = Format-StonkChart -Chart $Chart -Width 20 -Height 4 -Theme $theme -TimeZone $Zone
            $other = $Chart.PSObject.Copy()
            $other.Ticker = 'MSFT'
            $right = Format-StonkChart -Chart $other -Width 20 -Height 4 -Theme $theme -TimeZone $Zone
            $joined = Join-StonkChart -Charts @($left, $right) -Columns 2
            $line = @($joined -split "`n" | Where-Object { $_ -match 'AMD' } | Select-Object -First 1)
            $line | Should -Match 'AMD'
            $line | Should -Match 'MSFT'
            $line | Should -Match '   '
        }
    }
}

Describe 'config and Get-Stonk' {
    BeforeAll {
        $script:ConfigDir = Join-Path ([System.IO.Path]::GetTempPath()) ('psstonks-tests-' + [guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $script:ConfigDir | Out-Null
    }

    AfterAll {
        if (Test-Path $script:ConfigDir) {
            Remove-Item -LiteralPath $script:ConfigDir -Recurse -Force
        }
    }

    It 'stores favourites in the JSON config and removes them case-insensitively' {
        $path = Join-Path $script:ConfigDir 'roundtrip.json'
        $payload = New-YahooResponse -Close @(10, 11, 12, 13, 14, 15, 16, 17)
        InModuleScope PSStonks -Parameters @{ Path = $path; Payload = $payload } {
            param($Path, $Payload)
            Mock Invoke-RestMethod { $Payload }
            Get-Stonk -Save 'amd' -Name 'Advanced Micro Devices' -ConfigPath $Path | Should -Be 'Saved AMD (Advanced Micro Devices)'
            $saved = Read-StonkConfig -ConfigPath $Path
            $saved.favourites['AMD'] | Should -Be 'Advanced Micro Devices'
            Get-Stonk -Remove 'amd' -ConfigPath $Path | Should -Be 'Removed AMD from favourites'
            @(Read-StonkConfig -ConfigPath $Path).favourites.Keys.Count | Should -Be 0
            Get-Stonk -Remove 'AMD' -ConfigPath $Path | Should -Be 'AMD was not in favourites'
        }
    }

    It 'does not save a ticker Yahoo cannot chart' {
        $path = Join-Path $script:ConfigDir 'reject.json'
        $errorBody = [pscustomobject]@{
            chart = [pscustomobject]@{
                result = $null
                error  = [pscustomobject]@{ description = 'No data found' }
            }
        }
        InModuleScope PSStonks -Parameters @{ Path = $path; ErrorBody = $errorBody } {
            param($Path, $ErrorBody)
            Mock Invoke-RestMethod { $ErrorBody }
            { Get-Stonk -Save 'NOPE' -ConfigPath $Path } | Should -Throw -ExpectedMessage '*No data found*'
            Test-Path -LiteralPath $Path | Should -BeFalse
        }
    }

    It 'charts one or more tickers and saved favourites' {
        $path = Join-Path $script:ConfigDir 'charts.json'
        $payload = New-YahooResponse -Close @(100, 101, 102, 103, 104, 105, 106, 110) -Previous 100
        InModuleScope PSStonks -Parameters @{ Path = $path; Payload = $payload } {
            param($Path, $Payload)
            Mock Invoke-RestMethod { $Payload }
            Get-Stonk -ConfigPath $Path | Should -Match 'No favourites added'
            $saved = Get-Stonk -Save 'MSFT' -ConfigPath $Path
            $saved | Should -Be 'Saved MSFT (MSFT)'
            $favourite = Get-Stonk -ConfigPath $Path -Width 30 -Height 5
            $favourite | Should -Match 'MSFT'
            ($favourite -split "`n" | Where-Object { $_ -match '│' }).Count | Should -Be 5

            $pair = Get-Stonk -Symbol AMD, MSFT -Columns 2 -Width 24 -Height 4 -ConfigPath $Path
            $header = @($pair -split "`n" | Where-Object { $_ -match 'AMD' } | Select-Object -First 1)
            $header | Should -Match 'MSFT'

            $week = Get-Stonk -Symbol AMD -Week -Extra -Width 24 -Height 4 -ConfigPath $Path
            $week | Should -Match 'AMD'
        }
    }

    It 'requests the week window from Yahoo and can include the extra session' {
        $path = Join-Path $script:ConfigDir 'range.json'
        $payload = New-YahooResponse -Close @(10, 11, 12, 13, 14, 15, 16, 17)
        InModuleScope PSStonks -Parameters @{ Path = $path; Payload = $payload } {
            param($Path, $Payload)
            $script:Calls = [System.Collections.Generic.List[string]]::new()
            Mock Invoke-RestMethod {
                $script:Calls.Add([string]$Uri)
                $Payload
            }
            $null = Get-Stonk -Symbol AMD -Week -Extra -ConfigPath $Path -Width 30 -Height 4
            $script:Calls[0] | Should -Match 'interval=1h'
            $script:Calls[0] | Should -Match 'period1='
            $script:Calls[0] | Should -Match 'includePrePost=false'

            $script:Calls.Clear()
            $null = Get-Stonk -Symbol AMD -Extra -ConfigPath $Path -Width 30 -Height 4
            $script:Calls[0] | Should -Match 'interval=15m'
            $script:Calls[0] | Should -Match 'includePrePost=true'
            $script:Calls[0] | Should -Not -Match 'period1='
        }
    }

    It 'uses the config theme and favourite height' {
        $path = Join-Path $script:ConfigDir 'theme.json'
        @{
            defaultTheme     = 'braille'
            favouritesHeight = 4
            standaloneHeight = 6
            favourites       = @{ AMD = 'Advanced Micro Devices' }
        } | ConvertTo-Json | Set-Content -LiteralPath $path -Encoding utf8
        $payload = New-YahooResponse -Close @(10, 11, 12, 13, 14, 15, 16, 18) -Previous 10
        InModuleScope PSStonks -Parameters @{ Path = $path; Payload = $payload } {
            param($Path, $Payload)
            Mock Invoke-RestMethod { $Payload }
            $text = Get-Stonk -ConfigPath $Path -Width 36
            $text | Should -Match '[\u2800-\u28FF]'
            $text | Should -Not -Match '┌'
            ($text -split "`n" | Where-Object { $_ -match '│' }).Count | Should -Be 4
        }
    }

    It 'honours an explicit config path and PSSTONKS_CONFIG' {
        InModuleScope PSStonks {
            Get-StonkConfigPath -ConfigPath '/tmp/explicit.json' | Should -Be '/tmp/explicit.json'
        }
        $previous = $env:PSSTONKS_CONFIG
        try {
            $env:PSSTONKS_CONFIG = '/tmp/from-env.json'
            InModuleScope PSStonks {
                Get-StonkConfigPath | Should -Be '/tmp/from-env.json'
            }
        }
        finally {
            if ($null -eq $previous) {
                Remove-Item Env:PSSTONKS_CONFIG -ErrorAction SilentlyContinue
            }
            else {
                $env:PSSTONKS_CONFIG = $previous
            }
        }
    }

    It 'prints the module version and keeps private commands private' {
        InModuleScope PSStonks {
            Get-Stonk -Version | Should -Be 'PSStonks 1.0.0'
        }
        (Get-Command -Module PSStonks -CommandType Function).Name | Should -Be 'Get-Stonk'
        { Get-Stonk -Symbol AMD -Theme 'nope' -ConfigPath (Join-Path $script:ConfigDir 'unused.json') } | Should -Throw -ExpectedMessage '*Unknown theme*'
    }

    It 'selects ascii on a dumb terminal unless the theme was requested' {
        $path = Join-Path $script:ConfigDir 'dumb.json'
        $payload = New-YahooResponse -Close @(10, 11, 12, 13, 14, 15, 16, 18) -Previous 10
        $previous = $env:TERM
        try {
            $env:TERM = 'dumb'
            InModuleScope PSStonks -Parameters @{ Path = $path; Payload = $payload } {
                param($Path, $Payload)
                Mock Invoke-RestMethod { $Payload }
                (Resolve-StonkTheme -Name 'line').Name | Should -Be 'ascii'
                (Resolve-StonkTheme -Name 'braille' -Explicit).Name | Should -Be 'braille'
                $forced = Resolve-StonkTheme -Name 'line' -Explicit
                $forced.Grid | Should -Be '.'
                $forced.Marker | Should -Be '*'
                $auto = Get-Stonk -Symbol AMD -ConfigPath $Path -Width 30 -Height 6
                $auto | Should -Not -Match "`e\["
                $auto | Should -Not -Match '[┏━┓┃┣┫│┗┛┌]'
                $auto | Should -Match '\+[-]+\+'
                $line = Get-Stonk -Symbol AMD -Theme line -ConfigPath $Path -Width 30 -Height 6
                $line | Should -Not -Match "`e\["
                $line | Should -Match '┌'
                $line | Should -Match '\*'
                $line | Should -Not -Match '●'
            }
        }
        finally {
            if ($null -eq $previous) {
                Remove-Item Env:TERM -ErrorAction SilentlyContinue
            }
            else {
                $env:TERM = $previous
            }
        }
    }

    It 'rejects path traversal sequences like .. in ticker symbols' {
        $path = Join-Path $script:ConfigDir 'traversal.json'
        { Get-Stonk -Symbol '..' -ConfigPath $path } | Should -Throw -ExpectedMessage '*Invalid symbol*'
        { Get-Stonk -Symbol 'AMD..MSFT' -ConfigPath $path } | Should -Throw -ExpectedMessage '*Invalid symbol*'
        { Get-Stonk -Save '..' -ConfigPath $path } | Should -Throw -ExpectedMessage '*Invalid symbol*'
        InModuleScope PSStonks {
            { Get-YahooChartUri -Symbol '..' -Interval '15m' -Extra $false } | Should -Throw -ExpectedMessage '*Invalid symbol*'
        }
    }

    It 'rejects non-object JSON in config.json cleanly' {
        $arrayPath = Join-Path $script:ConfigDir 'array.json'
        Set-Content -LiteralPath $arrayPath -Value '["AMD", "MSFT"]' -Encoding utf8
        $singleObjArrayPath = Join-Path $script:ConfigDir 'single-obj-array.json'
        Set-Content -LiteralPath $singleObjArrayPath -Value '[{"defaultTheme":"ascii"}]' -Encoding utf8
        $scalarPath = Join-Path $script:ConfigDir 'scalar.json'
        Set-Content -LiteralPath $scalarPath -Value '"just a string"' -Encoding utf8

        InModuleScope PSStonks -Parameters @{ ArrayPath = $arrayPath; SingleObjArrayPath = $singleObjArrayPath; ScalarPath = $scalarPath } {
            param($ArrayPath, $SingleObjArrayPath, $ScalarPath)
            { Read-StonkConfig -ConfigPath $ArrayPath } | Should -Throw -ExpectedMessage '*expected a JSON object*'
            { Read-StonkConfig -ConfigPath $SingleObjArrayPath } | Should -Throw -ExpectedMessage '*expected a JSON object*'
            { Read-StonkConfig -ConfigPath $ScalarPath } | Should -Throw -ExpectedMessage '*expected a JSON object*'
        }
    }

    It 'displays saved favourite Name in the chart header' {
        $path = Join-Path $script:ConfigDir 'fav-name.json'
        @{
            defaultTheme     = 'line'
            favouritesHeight = 4
            standaloneHeight = 6
            favourites       = @{ AMD = 'Advanced Micro Devices' }
        } | ConvertTo-Json | Set-Content -LiteralPath $path -Encoding utf8
        $payload = New-YahooResponse -Close @(10, 11, 12, 13, 14, 15, 16, 18) -Previous 10
        InModuleScope PSStonks -Parameters @{ Path = $path; Payload = $payload } {
            param($Path, $Payload)
            Mock Invoke-RestMethod { $Payload }
            $text = Get-Stonk -ConfigPath $Path -Width 72
            $plain = $text -replace "`e\[[0-9;]*m", ''
            $plain | Should -Match 'AMD \(Advanced Micro Devices\)'
        }
    }

    It 'continues charting remaining symbols in a multi-symbol batch when one ticker fails' {
        $path = Join-Path $script:ConfigDir 'batch.json'
        $payload = New-YahooResponse -Close @(10, 11, 12, 13, 14, 15, 16, 18) -Previous 10
        $errorBody = [pscustomobject]@{
            chart = [pscustomobject]@{
                result = $null
                error  = [pscustomobject]@{ description = 'No data found' }
            }
        }
        InModuleScope PSStonks -Parameters @{ Path = $path; Payload = $payload; ErrorBody = $errorBody } {
            param($Path, $Payload, $ErrorBody)
            Mock Invoke-RestMethod {
                if ($Uri -match '/BADTICKER\?') { return $ErrorBody }
                return $Payload
            }
            $warnings = $null
            $text = Get-Stonk -Symbol AMD, BADTICKER, MSFT -ConfigPath $Path -Width 30 -Height 4 -WarningVariable warnings -WarningAction SilentlyContinue
            $plain = $text -replace "`e\[[0-9;]*m", ''
            $plain | Should -Match 'AMD'
            $plain | Should -Match 'MSFT'
            $warnings | Should -Not -BeNullOrEmpty
        }
    }
}
