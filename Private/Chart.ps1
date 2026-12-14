Set-StrictMode -Version Latest

$script:StonkThemes = @{
    line = [pscustomobject]@{ Up = '╱'; Flat = '─'; Down = '╲' }
    dot  = [pscustomobject]@{ Up = '·'; Flat = '·'; Down = '·' }
    icon = [pscustomobject]@{ Up = '⬆'; Flat = '❚'; Down = '⬇' }
}

function Format-StonkNumber {
    param([double]$Value)
    $Value.ToString('F2', [cultureinfo]::InvariantCulture)
}

function Get-StonkTheme {
    [CmdletBinding()]
    param([string]$Name)

    $key = 'line'
    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $key = $Name.ToLowerInvariant()
    }
    if (-not $script:StonkThemes.ContainsKey($key)) {
        throw 'Unknown theme, must be "line", "dot" or "icon"'
    }
    # Comma keeps the object intact. A bare hashtable would otherwise unroll.
    , $script:StonkThemes[$key]
}

function Get-StonkPriceWidth {
    param([double]$High)
    $text = Format-StonkNumber $High
    [Math]::Max(7, $text.Length)
}

function Get-StonkRow {
    param(
        [double]$Price,
        [double]$Low,
        [double]$High,
        [int]$Height
    )

    $range = $High - $Low
    if ($range -eq 0 -or $Height -le 1) {
        return [Math]::Floor($Height / 2)
    }

    $ratio = ($Price - $Low) / $range
    if ($ratio -lt 0) { $ratio = 0 }
    if ($ratio -gt 1) { $ratio = 1 }

    $row = $Height - [int][Math]::Floor($ratio * $Height)
    if ($row -ge $Height) { $row = $Height - 1 }
    if ($row -lt 0) { $row = 0 }
    $row
}

function Get-StonkSeries {
    <#
    .SYNOPSIS
        Down-sample bars so they fit the chart width and record each column.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Chart,
        [Parameter(Mandatory)][int]$Width
    )

    $bars = [System.Collections.Generic.List[object]]::new()
    foreach ($bar in @($Chart.Bars)) {
        $bars.Add($bar)
    }

    $length = $bars.Count
    if ($length -gt 0 -and $length -lt [Math]::Floor($Width / 5)) {
        $length = [Math]::Floor($Width / 3)
        if ($length -lt 1) {
            $length = 1
        }
    }

    if ($length -gt $Width -and $bars.Count -gt 0) {
        $mod = 2 * [int][Math]::Floor($bars.Count / $Width)
        if ($mod -lt 1) {
            $mod = 1
        }
        $sampled = [System.Collections.Generic.List[object]]::new()
        for ($i = 0; $i -lt $bars.Count; $i++) {
            if (($i % $mod) -eq 0) {
                $sampled.Add($bars[$i])
            }
        }
        $bars = $sampled
        $length = $bars.Count
    }

    $spacing = 1
    if ($length -gt 0) {
        $spacing = [int][Math]::Floor($Width / $length)
    }
    if ($spacing -lt 1) {
        $spacing = 1
    }

    $points = [System.Collections.Generic.List[object]]::new()
    for ($i = 0; $i -lt $bars.Count; $i++) {
        $x = $i * $spacing
        if ($x -ge $Width) {
            $x = $Width - 1
        }
        $points.Add([pscustomobject]@{
            Bar = $bars[$i]
            X   = $x
        })
    }

    [pscustomobject]@{
        Points  = $points
        Spacing = $spacing
    }
}

function ConvertTo-StonkLocalTime {
    param(
        [datetime]$Timestamp,
        [TimeZoneInfo]$TimeZone
    )
    $utc = if ($Timestamp.Kind -eq [DateTimeKind]::Utc) {
        $Timestamp
    }
    else {
        [datetime]::SpecifyKind($Timestamp, [DateTimeKind]::Utc)
    }
    [TimeZoneInfo]::ConvertTimeFromUtc($utc, $TimeZone)
}

function Format-StonkStamp {
    param(
        [datetime]$Timestamp,
        [switch]$Day,
        [TimeZoneInfo]$TimeZone
    )
    $local = ConvertTo-StonkLocalTime -Timestamp $Timestamp -TimeZone $TimeZone
    if ($Day) {
        return $local.ToString('d MMM', [cultureinfo]::InvariantCulture)
    }
    $local.ToString('h.mmtt', [cultureinfo]::InvariantCulture).ToLowerInvariant()
}

function Get-StonkBorder {
    param([string]$Left, [string]$Right, [int]$Width)
    $Left + ('━' * $Width) + $Right
}

function Format-StonkChart {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Chart,
        [Parameter(Mandatory)][int]$Width,
        [Parameter(Mandatory)][int]$Height,
        [Parameter(Mandatory)]$Theme,
        [TimeZoneInfo]$TimeZone = [TimeZoneInfo]::Local
    )

    if ($Width -lt 10) { $Width = 10 }
    if ($Height -lt 2) { $Height = 2 }

    $priceWidth = Get-StonkPriceWidth -High $Chart.High
    $inner = $priceWidth + 1 + $Width
    $series = Get-StonkSeries -Chart $Chart -Width $Width
    $colour = 92
    if ($Chart.Change -lt 0) {
        $colour = 91
    }

    $builder = [System.Text.StringBuilder]::new()
    [void]$builder.Append((Get-StonkBorder -Left '┏' -Right '┓' -Width $inner) + "`n")
    [void]$builder.Append(('┃' + (Format-StonkHeader -Chart $Chart -Inner $inner -TimeZone $TimeZone -Colour $colour) + '┃') + "`n")
    [void]$builder.Append((Get-StonkBorder -Left '┣' -Right '┫' -Width $inner) + "`n")

    $grid = New-Object 'string[,]' $Height, $Width
    $lastX = -1
    $lastY = -1
    $lastChar = $null
    foreach ($point in @($series.Points)) {
        $y = Get-StonkRow -Price ([double]$point.Bar.Close) -Low ([double]$Chart.Low) -High ([double]$Chart.High) -Height $Height
        $char = $Theme.Flat
        if ($lastX -ge 0 -and $point.X -gt $lastX) {
            if ($lastY -gt $y) {
                $char = $Theme.Up
            }
            elseif ($lastY -lt $y) {
                $char = $Theme.Down
            }
            $currentY = $lastY
            for ($step = 1; $step -lt ($point.X - $lastX); $step++) {
                if ($lastY -gt $y -and $currentY -gt $y) { $currentY-- }
                elseif ($lastY -lt $y -and $currentY -lt $y) { $currentY++ }
                $column = $lastX + $step
                if ($column -ge 0 -and $column -lt $Width -and $currentY -ge 0 -and $currentY -lt $Height) {
                    $grid[$currentY, $column] = $char
                }
            }
            if ($lastChar -eq '╱' -and $char -eq '╲') {
                $grid[$lastY, $lastX] = 'ʌ'
            }
            elseif ($lastChar -eq '╲' -and $char -eq '╱') {
                $grid[$lastY, $lastX] = '╱'
            }
        }
        if ($point.X -ge 0 -and $point.X -lt $Width) {
            $grid[$y, $point.X] = $char
        }
        $lastX = $point.X
        $lastY = $y
        $lastChar = $char
    }

    $increment = 0.0
    if ($Height -gt 0) {
        $increment = ([double]$Chart.High - [double]$Chart.Low) / $Height
    }
    for ($row = 0; $row -lt $Height; $row++) {
        $price = [double]$Chart.High - ($increment * $row)
        $label = (Format-StonkNumber $price).PadLeft($priceWidth)
        $plot = [System.Text.StringBuilder]::new()
        for ($column = 0; $column -lt $Width; $column++) {
            $cell = $grid[$row, $column]
            if ([string]::IsNullOrEmpty($cell)) {
                [void]$plot.Append(' ')
            }
            else {
                [void]$plot.Append($cell)
            }
        }
        [void]$builder.Append(('┃{0}│{1}{2}{3}┃' -f $label, "`e[${colour}m", $plot.ToString(), "`e[0m") + "`n")
    }

    [void]$builder.Append((Get-StonkBorder -Left '┣' -Right '┫' -Width $inner) + "`n")
    [void]$builder.Append(('┃' + (Format-StonkFooter -Series $series -Inner $inner -PriceWidth $priceWidth -TimeZone $TimeZone) + '┃') + "`n")
    [void]$builder.Append((Get-StonkBorder -Left '┗' -Right '┛' -Width $inner) + "`n")
    $builder.ToString()
}

function Format-StonkHeader {
    param(
        $Chart,
        [int]$Inner,
        [TimeZoneInfo]$TimeZone,
        [int]$Colour
    )

    $end = @($Chart.Bars)[-1].Timestamp
    $when = (ConvertTo-StonkLocalTime -Timestamp $end -TimeZone $TimeZone).ToString('ddd dd/MM/yyyy HH:mm', [cultureinfo]::InvariantCulture)
    $ticker = '{0,5}' -f $Chart.Ticker
    $left = " $ticker | "
    $middle = '{0} {1} ({2}% | {3})' -f @(
        (Format-StonkNumber $Chart.Close)
        $Chart.Currency
        (Format-StonkNumber $Chart.Change)
        (Format-StonkNumber $Chart.ChangeVal)
    )
    $tail = ' on {0} | Prev: {1} | {2}' -f $when, (Format-StonkNumber $Chart.Prev), $Chart.Exchange
    $plain = $left + $middle + $tail
    if ($plain.Length -gt $Inner) {
        $tail = ' on {0} | {1}' -f $when, $Chart.Exchange
        $plain = $left + $middle + $tail
    }
    if ($plain.Length -lt $Inner) {
        $plain = $plain.PadRight($Inner)
    }
    elseif ($plain.Length -gt $Inner) {
        $plain = $plain.Substring(0, $Inner)
    }

    $middleStart = $left.Length
    $middleEnd = [Math]::Min($Inner, $middleStart + $middle.Length)
    if ($middleEnd -lt $middleStart) {
        $middleEnd = $middleStart
    }
    $head = $plain.Substring(0, $middleStart)
    $body = $plain.Substring($middleStart, $middleEnd - $middleStart)
    $rest = ''
    if ($middleEnd -lt $plain.Length) {
        $rest = $plain.Substring($middleEnd)
    }
    "`e[95m${head}`e[${Colour}m${body}`e[95m${rest}`e[0m"
}

function Format-StonkFooter {
    param(
        $Series,
        [int]$Inner,
        [int]$PriceWidth,
        [TimeZoneInfo]$TimeZone
    )

    $buffer = New-Object 'char[]' $Inner
    for ($i = 0; $i -lt $Inner; $i++) {
        $buffer[$i] = ' '
    }

    $points = @($Series.Points)
    if ($points.Count -eq 0) {
        return -join $buffer
    }

    $span = 0.0
    if ($points.Count -ge 2) {
        $span = [Math]::Abs(($points[-1].Bar.Timestamp - $points[0].Bar.Timestamp).TotalSeconds)
    }
    $useDay = $span -gt 86400
    $offset = $PriceWidth + 1
    $cursor = $offset
    $last = $points.Count - 1

    for ($index = 0; $index -lt $points.Count; $index++) {
        $point = $points[$index]
        $label = Format-StonkStamp -Timestamp $point.Bar.Timestamp -Day:$useDay -TimeZone $TimeZone
        $pos = $offset + [int]$point.X
        if ($index -eq $last -and $pos -lt $cursor) {
            $pos = $cursor
        }
        if (($pos + $label.Length) -gt $Inner) {
            $pos = $Inner - $label.Length
        }
        if ($pos -lt $cursor -or $pos -lt 0) {
            continue
        }
        for ($c = 0; $c -lt $label.Length; $c++) {
            $buffer[$pos + $c] = $label[$c]
        }
        $cursor = $pos + $label.Length + 2
    }

    -join $buffer
}

function Join-StonkChart {
    [CmdletBinding()]
    param(
        [string[]]$Charts,
        [int]$Columns = 1
    )

    if ($null -eq $Charts -or $Charts.Count -eq 0) {
        return ''
    }
    if ($Columns -lt 1) {
        $Columns = 1
    }

    $blocks = [System.Collections.Generic.List[object]]::new()
    foreach ($chart in $Charts) {
        $blocks.Add(@($chart -split "`n"))
    }

    $builder = [System.Text.StringBuilder]::new()
    for ($start = 0; $start -lt $blocks.Count; ) {
        $stop = [Math]::Min($start + $Columns, $blocks.Count)
        $lineCount = 0
        for ($i = $start; $i -lt $stop; $i++) {
            if ($blocks[$i].Count -gt $lineCount) {
                $lineCount = $blocks[$i].Count
            }
        }
        for ($line = 0; $line -lt $lineCount; $line++) {
            for ($i = $start; $i -lt $stop; $i++) {
                $text = ''
                if ($line -lt $blocks[$i].Count) {
                    $text = [string]$blocks[$i][$line]
                }
                [void]$builder.Append($text)
                if ($i -lt ($stop - 1)) {
                    [void]$builder.Append('   ')
                }
            }
            [void]$builder.Append("`n")
        }
        $start = $stop
    }
    $builder.ToString()
}
