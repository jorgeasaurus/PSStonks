Set-StrictMode -Version Latest

function Get-StonkConfigPath {
    [CmdletBinding()]
    param([string]$ConfigPath)

    if (-not [string]::IsNullOrWhiteSpace($ConfigPath)) {
        return $ConfigPath
    }
    if (-not [string]::IsNullOrWhiteSpace($env:PSSTONKS_CONFIG)) {
        return $env:PSSTONKS_CONFIG
    }

    if ($IsWindows) {
        $root = $env:APPDATA
        if ([string]::IsNullOrWhiteSpace($root)) {
            $root = Join-Path $HOME 'AppData\Roaming'
        }
    }
    else {
        $root = $env:XDG_CONFIG_HOME
        if ([string]::IsNullOrWhiteSpace($root)) {
            $root = Join-Path $HOME '.config'
        }
    }

    Join-Path (Join-Path $root 'psstonks') 'config.json'
}

function Get-StonkConfigDefault {
    [pscustomobject]@{
        defaultTheme     = 'line'
        favouritesHeight = 12
        standaloneHeight = 12
        favourites       = @{}
    }
}

function Read-StonkConfig {
    [CmdletBinding()]
    param([string]$ConfigPath)

    $path = Get-StonkConfigPath -ConfigPath $ConfigPath
    $defaults = Get-StonkConfigDefault
    if (-not (Test-Path -LiteralPath $path)) {
        return $defaults
    }

    $raw = Get-Content -LiteralPath $path -Raw -Encoding utf8
    if ([string]::IsNullOrWhiteSpace($raw)) {
        return $defaults
    }

    try {
        $parsed = $raw | ConvertFrom-Json -AsHashtable -NoEnumerate
    }
    catch {
        throw "Could not read config at ${path}: $($_.Exception.Message)"
    }

    if ($null -eq $parsed -or $parsed -isnot [System.Collections.IDictionary]) {
        throw "Could not read config at ${path}: expected a JSON object"
    }

    $theme = $defaults.defaultTheme
    if ($parsed.ContainsKey('defaultTheme') -and -not [string]::IsNullOrWhiteSpace([string]$parsed['defaultTheme'])) {
        $theme = [string]$parsed['defaultTheme']
    }

    $favouritesHeight = $defaults.favouritesHeight
    if ($parsed.ContainsKey('favouritesHeight') -and $null -ne $parsed['favouritesHeight']) {
        $favouritesHeight = [int]$parsed['favouritesHeight']
    }

    $standaloneHeight = $defaults.standaloneHeight
    if ($parsed.ContainsKey('standaloneHeight') -and $null -ne $parsed['standaloneHeight']) {
        $standaloneHeight = [int]$parsed['standaloneHeight']
    }

    $favourites = @{}
    if ($parsed.ContainsKey('favourites') -and $parsed['favourites'] -is [System.Collections.IDictionary]) {
        foreach ($key in @($parsed['favourites'].Keys)) {
            $favourites[[string]$key] = [string]$parsed['favourites'][$key]
        }
    }

    [pscustomobject]@{
        defaultTheme     = $theme
        favouritesHeight = $favouritesHeight
        standaloneHeight = $standaloneHeight
        favourites       = $favourites
        Path             = $path
    }
}

function Write-StonkConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [string]$ConfigPath
    )

    $path = Get-StonkConfigPath -ConfigPath $ConfigPath
    $directory = Split-Path -Parent $path
    if (-not [string]::IsNullOrWhiteSpace($directory) -and -not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    $payload = [ordered]@{
        defaultTheme     = [string]$Config.defaultTheme
        favouritesHeight = [int]$Config.favouritesHeight
        standaloneHeight = [int]$Config.standaloneHeight
        favourites       = $Config.favourites
    }
    $json = $payload | ConvertTo-Json -Depth 5
    Set-Content -LiteralPath $path -Value $json -Encoding utf8
    $path
}

function Save-StonkFavourite {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Symbol,
        [string]$Name,
        [string]$ConfigPath
    )

    $symbol = $Symbol.ToUpperInvariant()
    $display = $symbol
    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $display = $Name
    }

    $config = Read-StonkConfig -ConfigPath $ConfigPath
    $config.favourites[$symbol] = $display
    Write-StonkConfig -Config $config -ConfigPath $ConfigPath | Out-Null
    [pscustomobject]@{
        Symbol = $symbol
        Name   = $display
    }
}

function Remove-StonkFavourite {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$Symbol,
        [string]$ConfigPath
    )

    $symbol = $Symbol.ToUpperInvariant()
    $config = Read-StonkConfig -ConfigPath $ConfigPath
    $match = @($config.favourites.Keys) | Where-Object { $_.ToUpperInvariant() -eq $symbol } | Select-Object -First 1
    if ($match -and $PSCmdlet.ShouldProcess($symbol, 'Remove favourite')) {
        $config.favourites.Remove($match)
        Write-StonkConfig -Config $config -ConfigPath $ConfigPath | Out-Null
    }
    [pscustomobject]@{
        Symbol  = $symbol
        Removed = [bool]$match
    }
}
