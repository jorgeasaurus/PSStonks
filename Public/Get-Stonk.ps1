Set-StrictMode -Version Latest

function Get-Stonk {
    <#
    .SYNOPSIS
        Draw stock price charts in the terminal.

    .DESCRIPTION
        PowerShell port of ericm/stonks. Fetches Yahoo Finance chart data and
        prints a coloured price chart for one or more tickers. With no ticker,
        charts saved favourites.

    .PARAMETER Symbol
        One or more ticker symbols, in Yahoo Finance form. Omit to chart favourites.

    .PARAMETER Interval
        Bar size, for example 1m, 5m, 15m, 1h, or 1d. The default is 15m.
        Week, Year, and YearToDate choose their own interval.

    .PARAMETER Days
        Chart the local calendar day this many days ago, from 00:00 through 23:59:59.

    .PARAMETER Week
        Chart the last 7 days with 1 hour bars.

    .PARAMETER Year
        Chart the last year with 5 day bars.

    .PARAMETER YearToDate
        Chart from 1 January of this year with 5 day bars.

    .PARAMETER Extra
        Include pre-market and post-market bars. Applies only to the live intraday query.

    .PARAMETER Theme
        line (default), ascii, or braille. Defaults to defaultTheme in the config file.
        line is a continuous box-drawing stroke with a shaded area, a dotted grid, and a last-close marker.
        ascii uses - | + , a dot grid, and a star marker. It is selected automatically when TERM is dumb
        or the output encoding is ASCII, unless Theme is passed explicitly. braille is opt-in.

    .PARAMETER Width
        Width of the plot in columns. Default 80.
        PowerShell parameter names are not case-sensitive, so this is -Width rather than -W.

    .PARAMETER Columns
        How many charts to print side by side. Default 1.

    .PARAMETER Save
        Add a ticker to favourites after Yahoo Finance recognises it.

    .PARAMETER Name
        Optional display name stored with -Save.

    .PARAMETER Remove
        Remove a ticker from favourites.

    .PARAMETER Version
        Print the PSStonks version.

    .PARAMETER Height
        Plot height in rows. Defaults to standaloneHeight or favouritesHeight in config.

    .PARAMETER ConfigPath
        JSON config file to read and write. Overrides PSSTONKS_CONFIG and the default path.

    .EXAMPLE
        Get-Stonk AMD

    .EXAMPLE
        stonks -w AMD MSFT

    .EXAMPLE
        stonks -s AMD -n "Advanced Micro Devices"

    .EXAMPLE
        stonks -t braille -i 5m AMD

    .NOTES
        Based on https://github.com/ericm/stonks by ericm. Chart data comes from
        the Yahoo Finance chart API.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Position = 0, ValueFromRemainingArguments)]
        [Alias('Ticker')]
        [string[]]$Symbol,

        [Alias('i')]
        [string]$Interval = '15m',

        [Alias('d')]
        [int]$Days = 0,

        [Alias('w')]
        [switch]$Week,

        [Alias('y')]
        [switch]$Year,

        [Alias('ytd')]
        [switch]$YearToDate,

        [Alias('e')]
        [switch]$Extra,

        [Alias('t')]
        [string]$Theme,

        [int]$Width = 80,

        [Alias('C')]
        [int]$Columns = 1,

        [Alias('s')]
        [string]$Save,

        [Alias('n')]
        [string]$Name,

        [Alias('r')]
        [string]$Remove,

        [Alias('v')]
        [switch]$Version,

        [int]$Height = 0,

        [string]$ConfigPath
    )

    if ($Version) {
        $manifestPath = Join-Path $script:PSStonksRoot 'PSStonks.psd1'
        $manifest = Import-PowerShellDataFile -Path $manifestPath
        return "PSStonks $($manifest.ModuleVersion)"
    }

    if (-not [string]::IsNullOrWhiteSpace($Remove)) {
        $removed = Remove-StonkFavourite -Symbol $Remove -ConfigPath $ConfigPath
        if ($removed.Removed) {
            return "Removed $($removed.Symbol) from favourites"
        }
        return "$($removed.Symbol) was not in favourites"
    }

    if (-not [string]::IsNullOrWhiteSpace($Save)) {
        if (-not (Test-StonkSymbol -Symbol $Save)) {
            throw "Invalid symbol '$Save'"
        }
        $null = Get-YahooChart -Symbol $Save -Interval '15m'
        $saved = Save-StonkFavourite -Symbol $Save -Name $Name -ConfigPath $ConfigPath
        return "Saved $($saved.Symbol) ($($saved.Name))"
    }

    $symbols = @()
    if ($Symbol) {
        $symbols = @($Symbol | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    }
    foreach ($item in $symbols) {
        if (-not (Test-StonkSymbol -Symbol $item)) {
            throw "Invalid symbol '$item'"
        }
    }

    $queryParams = @{
        Interval   = $Interval
        Week       = $Week
        Year       = $Year
        YearToDate = $YearToDate
        Extra      = $Extra
    }
    if ($PSBoundParameters.ContainsKey('Days')) {
        $queryParams['Days'] = $Days
    }
    $query = Resolve-StonkQuery @queryParams
    $config = Read-StonkConfig -ConfigPath $ConfigPath
    $explicitTheme = $PSBoundParameters.ContainsKey('Theme')
    $requestedTheme = [string]$config.defaultTheme
    if ($explicitTheme) {
        $requestedTheme = $Theme
    }
    $chartTheme = Resolve-StonkTheme -Name $requestedTheme -Explicit:$explicitTheme

    $charts = [System.Collections.Generic.List[string]]::new()
    if ($symbols.Count -eq 0) {
        $plotHeight = [int]$config.favouritesHeight
        if ($Height -gt 0) {
            $plotHeight = $Height
        }
        $favouriteSymbols = @($config.favourites.Keys | Sort-Object)
        if ($favouriteSymbols.Count -eq 0) {
            return 'No favourites added. You can add them in the format ''stonks -s AMD -n "Advanced Micro Devices"'''
        }
        foreach ($favourite in $favouriteSymbols) {
            try {
                $data = Get-StonkChartData -Symbol $favourite -Query $query
                $favName = [string]$config.favourites[$favourite]
                if (-not [string]::IsNullOrWhiteSpace($favName) -and $favName -ne [string]$data.Ticker) {
                    $data | Add-Member -NotePropertyName 'DisplayName' -NotePropertyValue $favName -Force
                }
                $charts.Add((Format-StonkChart -Chart $data -Width $Width -Height $plotHeight -Theme $chartTheme))
            }
            catch {
                Write-Warning $_.Exception.Message
            }
        }
    }
    else {
        $plotHeight = [int]$config.standaloneHeight
        if ($Height -gt 0) {
            $plotHeight = $Height
        }
        foreach ($item in $symbols) {
            if ($symbols.Count -gt 1) {
                try {
                    $data = Get-StonkChartData -Symbol $item -Query $query
                    $charts.Add((Format-StonkChart -Chart $data -Width $Width -Height $plotHeight -Theme $chartTheme))
                }
                catch {
                    Write-Warning $_.Exception.Message
                }
            }
            else {
                $data = Get-StonkChartData -Symbol $item -Query $query
                $charts.Add((Format-StonkChart -Chart $data -Width $Width -Height $plotHeight -Theme $chartTheme))
            }
        }
    }

    if ($charts.Count -eq 0) {
        return ''
    }
    Join-StonkChart -Charts @($charts) -Columns $Columns
}

function Get-StonkChartData {
    param(
        [Parameter(Mandatory)][string]$Symbol,
        [Parameter(Mandatory)]$Query
    )

    $request = @{
        Symbol   = $Symbol
        Interval = $Query.Interval
        Extra    = [bool]$Query.Extra
    }
    if ($null -ne $Query.Start) {
        $request.Start = $Query.Start
    }
    if ($null -ne $Query.End) {
        $request.End = $Query.End
    }
    Get-YahooChart @request
}
