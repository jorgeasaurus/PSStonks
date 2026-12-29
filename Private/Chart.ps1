Set-StrictMode -Version Latest

$script:StonkBoxGlyph = @{
    10 = '─'; 5 = '│'; 6 = '┌'; 12 = '┐'; 3 = '└'; 9 = '┘'
    7 = '├'; 13 = '┤'; 11 = '┴'; 14 = '┬'; 15 = '┼'
    1 = '│'; 4 = '│'; 2 = '─'; 8 = '─'
}
$script:StonkAsciiGlyph = @{
    10 = '-'; 5 = '|'; 6 = '+'; 12 = '+'; 3 = '+'; 9 = '+'
    7 = '+'; 13 = '+'; 11 = '+'; 14 = '+'; 15 = '+'
    1 = '|'; 4 = '|'; 2 = '-'; 8 = '-'
}

function Format-StonkNumber {
    param([double]$Value)
    $Value.ToString('F2', [cultureinfo]::InvariantCulture)
}

function Test-StonkUnicodeOutput {
    # Only two obvious cases. A real terminal with UTF-8 keeps the line theme.
    if ($env:TERM -eq 'dumb') {
        return $false
    }
    $encoding = $null
    try {
        $encoding = [Console]::OutputEncoding
    }
    catch {
        return $true
    }
    if ($null -eq $encoding) {
        return $true
    }
    if ($encoding.CodePage -eq 20127) {
        return $false
    }
    $webName = [string]$encoding.WebName
    if ($webName -eq 'us-ascii' -or $webName -eq 'ascii') {
        return $false
    }
    return $true
}

function Get-StonkTheme {
    [CmdletBinding()]
    param([string]$Name)

    $key = 'line'
    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $key = $Name.ToLowerInvariant()
    }
    $theme = switch ($key) {
        'line' {
            [pscustomobject]@{ Name = 'line'; Style = 'box'; Grid = '·'; Marker = '●'; Fill = '░' }
        }
        'ascii' {
            [pscustomobject]@{ Name = 'ascii'; Style = 'ascii'; Grid = '.'; Marker = '*'; Fill = '' }
        }
        'braille' {
            [pscustomobject]@{ Name = 'braille'; Style = 'braille'; Grid = ''; Marker = ''; Fill = '' }
        }
        default {
            throw 'Unknown theme, must be "line", "ascii" or "braille"'
        }
    }
    $theme
}

function Resolve-StonkTheme {
    [CmdletBinding()]
    param(
        [string]$Name,
        [switch]$Explicit
    )

    $key = 'line'
    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $key = $Name.ToLowerInvariant()
    }
    elseif ($Explicit) {
        throw 'Unknown theme, must be "line", "ascii" or "braille"'
    }

    # Braille stays opt-in. Ascii is selected only when the default line theme cannot be shown.
    if (-not $Explicit -and $key -eq 'line' -and -not (Test-StonkUnicodeOutput)) {
        $key = 'ascii'
    }

    $theme = Get-StonkTheme -Name $key
    if ($theme.Name -eq 'line' -and -not (Test-StonkUnicodeOutput)) {
        $theme.Grid = '.'
        $theme.Marker = '*'
    }
    $theme
}

function Get-StonkPriceWidth {
    param([double]$High)
    $text = Format-StonkNumber $High
    [Math]::Max(7, $text.Length)
}

function Get-StonkCloseRange {
    param($Chart)

    $bars = @($Chart.Bars)
    if ($bars.Count -eq 0) {
        throw 'No bars were found to plot'
    }
    $min = [double]$bars[0].Close
    $max = $min
    foreach ($bar in $bars) {
        $close = [double]$bar.Close
        if ($close -lt $min) { $min = $close }
        if ($close -gt $max) { $max = $close }
    }
    [pscustomobject]@{ Min = $min; Max = $max; Bars = $bars }
}

function Get-StonkFittedRow {
    param(
        [double]$Price,
        [double]$Min,
        [double]$Max,
        [int]$Height
    )

    if ($Max -eq $Min -or $Height -le 1) {
        return [int][Math]::Floor($Height / 2)
    }
    $ratio = ($Price - $Min) / ($Max - $Min)
    if ($ratio -lt 0) { $ratio = 0 }
    if ($ratio -gt 1) { $ratio = 1 }
    $row = ($Height - 1) - [int][Math]::Round($ratio * ($Height - 1))
    if ($row -lt 0) { return 0 }
    if ($row -ge $Height) { return $Height - 1 }
    $row
}

function Get-StonkColumnClose {
    param($Bars, [int]$Width)

    $count = @($Bars).Count
    $values = New-Object 'double[]' $Width
    for ($column = 0; $column -lt $Width; $column++) {
        if ($count -le 1) {
            $values[$column] = [double]$Bars[0].Close
            continue
        }
        $position = $column * ($count - 1) / ($Width - 1)
        $index = [int][Math]::Floor($position)
        $fraction = $position - $index
        $next = [Math]::Min($index + 1, $count - 1)
        $start = [double]$Bars[$index].Close
        $end = [double]$Bars[$next].Close
        $values[$column] = $start + (($end - $start) * $fraction)
    }
    , $values
}

function Add-StonkStrokeBit {
    param($Mask, [int]$Row, [int]$Column, [int]$Bit)
    $Mask[$Row, $Column] = $Mask[$Row, $Column] -bor $Bit
}

function Get-StonkStroke {
    param([int[]]$Rows, [int]$Height, $Glyphs)

    $width = $Rows.Count
    $mask = New-Object 'int[,]' $Height, $width
    for ($column = 0; $column -lt ($width - 1); $column++) {
        $y0 = $Rows[$column]
        $y1 = $Rows[$column + 1]
        $next = $column + 1
        Add-StonkStrokeBit -Mask $mask -Row $y0 -Column $column -Bit 2
        Add-StonkStrokeBit -Mask $mask -Row $y0 -Column $next -Bit 8
        if ($y1 -eq $y0) { continue }
        $step = [Math]::Sign($y1 - $y0)
        for ($row = $y0; $row -ne $y1; $row += $step) {
            $toward = $row + $step
            if ($step -gt 0) {
                Add-StonkStrokeBit -Mask $mask -Row $row -Column $next -Bit 4
                Add-StonkStrokeBit -Mask $mask -Row $toward -Column $next -Bit 1
            }
            else {
                Add-StonkStrokeBit -Mask $mask -Row $row -Column $next -Bit 1
                Add-StonkStrokeBit -Mask $mask -Row $toward -Column $next -Bit 4
            }
        }
    }

    $cell = New-Object 'string[,]' $Height, $width
    $kind = New-Object 'string[,]' $Height, $width
    for ($row = 0; $row -lt $Height; $row++) {
        for ($column = 0; $column -lt $width; $column++) {
            $bits = $mask[$row, $column]
            $kind[$row, $column] = 'empty'
            $cell[$row, $column] = ' '
            if ($bits -ne 0) {
                $kind[$row, $column] = 'stroke'
                if ($Glyphs.ContainsKey($bits)) {
                    $cell[$row, $column] = [string]$Glyphs[$bits]
                }
                else {
                    $cell[$row, $column] = '+'
                }
            }
        }
    }
    [pscustomobject]@{ Cell = $cell; Kind = $kind }
}

function Get-StonkBraillePlot {
    param($Bars, [double]$Min, [double]$Max, [int]$Width, [int]$Height)

    $dotWidth = $Width * 2
    $dotHeight = $Height * 4
    $samples = Get-StonkColumnClose -Bars $Bars -Width $dotWidth
    $rows = New-Object 'int[]' $dotWidth
    for ($index = 0; $index -lt $dotWidth; $index++) {
        $rows[$index] = Get-StonkFittedRow -Price $samples[$index] -Min $Min -Max $Max -Height $dotHeight
    }
    $dots = New-Object 'bool[,]' $dotHeight, $dotWidth
    for ($column = 0; $column -lt ($dotWidth - 1); $column++) {
        $x = $column
        $y = $rows[$column]
        $targetX = $column + 1
        $targetY = $rows[$targetX]
        $deltaX = [Math]::Abs($targetX - $x)
        $deltaY = -[Math]::Abs($targetY - $y)
        $stepY = 1
        if ($y -ge $targetY) { $stepY = -1 }
        $remainder = $deltaX + $deltaY
        while ($true) {
            if ($x -ge 0 -and $x -lt $dotWidth -and $y -ge 0 -and $y -lt $dotHeight) {
                $dots[$y, $x] = $true
            }
            if ($x -eq $targetX -and $y -eq $targetY) { break }
            $twice = 2 * $remainder
            if ($twice -ge $deltaY) { $remainder += $deltaY; $x += 1 }
            if ($twice -le $deltaX) { $remainder += $deltaX; $y += $stepY }
        }
    }

    $bit = @{
        '0,0' = 0x01; '0,1' = 0x02; '0,2' = 0x04; '0,3' = 0x40
        '1,0' = 0x08; '1,1' = 0x10; '1,2' = 0x20; '1,3' = 0x80
    }
    $cell = New-Object 'string[,]' $Height, $Width
    $kind = New-Object 'string[,]' $Height, $Width
    for ($row = 0; $row -lt $Height; $row++) {
        for ($column = 0; $column -lt $Width; $column++) {
            $mask = 0
            for ($dotRow = 0; $dotRow -lt 4; $dotRow++) {
                for ($dotColumn = 0; $dotColumn -lt 2; $dotColumn++) {
                    $sourceRow = ($row * 4) + $dotRow
                    $sourceColumn = ($column * 2) + $dotColumn
                    if ($dots[$sourceRow, $sourceColumn]) {
                        $mask = $mask -bor $bit["$dotColumn,$dotRow"]
                    }
                }
            }
            if ($mask -eq 0) {
                $cell[$row, $column] = ' '
                $kind[$row, $column] = 'empty'
            }
            else {
                $cell[$row, $column] = [string]([char](0x2800 + $mask))
                $kind[$row, $column] = 'stroke'
            }
        }
    }
    [pscustomobject]@{ Cell = $cell; Kind = $kind }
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

function Test-StonkColorOutput {
    param($Theme)

    if ($null -ne $Theme -and $Theme.Style -eq 'ascii') {
        return $false
    }
    if ($env:TERM -eq 'dumb') {
        return $false
    }
    if (-not [string]::IsNullOrEmpty($env:NO_COLOR)) {
        return $false
    }
    $psStyleVar = Get-Variable -Name PSStyle -ErrorAction SilentlyContinue
    if ($null -ne $psStyleVar -and $null -ne $psStyleVar.Value -and [string]$psStyleVar.Value.OutputRendering -eq 'PlainText') {
        return $false
    }
    return $true
}

function Get-StonkBorder {
    param(
        [string]$Left,
        [string]$Right,
        [int]$Width,
        [string]$Fill = '━'
    )
    $Left + ($Fill * $Width) + $Right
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

    $range = Get-StonkCloseRange -Chart $Chart
    $priceWidth = [Math]::Max((Get-StonkPriceWidth -High $range.Max), (Get-StonkPriceWidth -High $range.Min))
    $inner = $priceWidth + 1 + $Width
    $samples = Get-StonkColumnClose -Bars $range.Bars -Width $Width
    $rows = New-Object 'int[]' $Width
    for ($column = 0; $column -lt $Width; $column++) {
        $rows[$column] = Get-StonkFittedRow -Price $samples[$column] -Min $range.Min -Max $range.Max -Height $Height
    }

    if ($Theme.Style -eq 'braille') {
        $drawn = Get-StonkBraillePlot -Bars $range.Bars -Min $range.Min -Max $range.Max -Width $Width -Height $Height
    }
    else {
        $glyphs = $script:StonkBoxGlyph
        if ($Theme.Style -eq 'ascii') { $glyphs = $script:StonkAsciiGlyph }
        $drawn = Get-StonkStroke -Rows $rows -Height $Height -Glyphs $glyphs
        $cell = $drawn.Cell
        $kind = $drawn.Kind
        for ($column = 0; $column -lt $Width; $column++) {
            $bottom = -1
            for ($row = 0; $row -lt $Height; $row++) {
                if ($kind[$row, $column] -eq 'stroke') { $bottom = $row }
            }
            for ($row = 0; $row -lt $Height; $row++) {
                if ($kind[$row, $column] -ne 'empty') { continue }
                if (-not [string]::IsNullOrEmpty([string]$Theme.Fill) -and $bottom -ge 0 -and $row -gt $bottom) {
                    $cell[$row, $column] = [string]$Theme.Fill
                    $kind[$row, $column] = 'fill'
                }
                elseif (-not [string]::IsNullOrEmpty([string]$Theme.Grid) -and (($row % 3) -eq 0)) {
                    $cell[$row, $column] = [string]$Theme.Grid
                    $kind[$row, $column] = 'grid'
                }
            }
        }
        if (-not [string]::IsNullOrEmpty([string]$Theme.Marker)) {
            $cell[$rows[$Width - 1], ($Width - 1)] = [string]$Theme.Marker
            $kind[$rows[$Width - 1], ($Width - 1)] = 'marker'
        }
    }

    $colour = 92
    if ($Chart.Change -lt 0) {
        $colour = 91
    }
    $useAsciiBorder = $Theme.Style -eq 'ascii'
    $useColor = Test-StonkColorOutput -Theme $Theme

    if ($useAsciiBorder) {
        $topLeft = '+'; $topRight = '+'; $midLeft = '+'; $midRight = '+'
        $botLeft = '+'; $botRight = '+'; $hFill = '-'; $vSide = '|'; $vAxis = '|'
    }
    else {
        $topLeft = '┏'; $topRight = '┓'; $midLeft = '┣'; $midRight = '┫'
        $botLeft = '┗'; $botRight = '┛'; $hFill = '━'; $vSide = '┃'; $vAxis = '│'
    }

    $timePoints = [System.Collections.Generic.List[object]]::new()
    $barCount = @($range.Bars).Count
    for ($index = 0; $index -lt $barCount; $index++) {
        $x = 0
        if ($barCount -gt 1) {
            $x = [int][Math]::Round($index * ($Width - 1) / ($barCount - 1))
        }
        $timePoints.Add([pscustomobject]@{ Bar = $range.Bars[$index]; X = $x })
    }
    $series = [pscustomobject]@{ Points = $timePoints }

    $builder = [System.Text.StringBuilder]::new()
    [void]$builder.Append((Get-StonkBorder -Left $topLeft -Right $topRight -Width $inner -Fill $hFill) + "`n")
    [void]$builder.Append(($vSide + (Format-StonkHeader -Chart $Chart -Inner $inner -TimeZone $TimeZone -Colour $colour -UseColor $useColor) + $vSide) + "`n")
    [void]$builder.Append((Get-StonkBorder -Left $midLeft -Right $midRight -Width $inner -Fill $hFill) + "`n")

    for ($row = 0; $row -lt $Height; $row++) {
        $ratio = 1.0
        if ($Height -gt 1) { $ratio = 1 - ($row / ($Height - 1)) }
        $price = $range.Min + (($range.Max - $range.Min) * $ratio)
        $label = (Format-StonkNumber $price).PadLeft($priceWidth)
        $plot = [System.Text.StringBuilder]::new()
        $activeColour = $null
        for ($column = 0; $column -lt $Width; $column++) {
            $plotKind = $drawn.Kind[$row, $column]
            $plotCell = [string]$drawn.Cell[$row, $column]
            if ([string]::IsNullOrEmpty($plotCell)) { $plotCell = ' ' }

            if ($useColor) {
                $targetColour = $null
                if ($plotKind -eq 'stroke') {
                    $targetColour = $colour
                }
                elseif ($plotKind -eq 'fill' -or $plotKind -eq 'grid' -or $plotKind -eq 'marker') {
                    $targetColour = 90
                }
                if ($null -ne $targetColour -and $targetColour -ne $activeColour) {
                    [void]$plot.Append("`e[${targetColour}m")
                    $activeColour = $targetColour
                }
            }
            [void]$plot.Append($plotCell)
        }
        if ($useColor -and $null -ne $activeColour) {
            [void]$plot.Append("`e[0m")
        }
        [void]$builder.Append(('{0}{1}{2}{3}{0}' -f $vSide, $label, $vAxis, $plot.ToString()) + "`n")
    }

    [void]$builder.Append((Get-StonkBorder -Left $midLeft -Right $midRight -Width $inner -Fill $hFill) + "`n")
    [void]$builder.Append(($vSide + (Format-StonkFooter -Series $series -Inner $inner -PriceWidth $priceWidth -TimeZone $TimeZone) + $vSide) + "`n")
    [void]$builder.Append((Get-StonkBorder -Left $botLeft -Right $botRight -Width $inner -Fill $hFill) + "`n")
    $builder.ToString()
}

function Format-StonkHeader {
    param(
        $Chart,
        [int]$Inner,
        [TimeZoneInfo]$TimeZone,
        [int]$Colour,
        [bool]$UseColor = $true
    )

    $end = @($Chart.Bars)[-1].Timestamp
    $when = (ConvertTo-StonkLocalTime -Timestamp $end -TimeZone $TimeZone).ToString('ddd dd/MM/yyyy HH:mm', [cultureinfo]::InvariantCulture)
    $displayName = $null
    if ($Chart.PSObject.Properties['DisplayName']) {
        $displayName = [string]$Chart.DisplayName
    }
    $tickerLabel = if (-not [string]::IsNullOrWhiteSpace($displayName) -and $displayName -ne [string]$Chart.Ticker) {
        '{0} ({1})' -f $Chart.Ticker, $displayName
    }
    else {
        '{0,5}' -f $Chart.Ticker
    }
    $left = " $tickerLabel | "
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

    if (-not $UseColor) {
        return $plain
    }

    $middleStart = [Math]::Max(0, [Math]::Min($left.Length, $Inner))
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
