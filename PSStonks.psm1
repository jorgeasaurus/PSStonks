Set-StrictMode -Version Latest

$script:PSStonksRoot = $PSScriptRoot

foreach ($folder in @('Private', 'Public')) {
    $path = Join-Path $PSScriptRoot $folder
    Get-ChildItem -Path $path -Filter '*.ps1' | ForEach-Object {
        . $_.FullName
    }
}

Set-Alias -Name stonks -Value Get-Stonk
Set-Alias -Name Show-StonkChart -Value Get-Stonk

Export-ModuleMember -Function Get-Stonk -Alias stonks, Show-StonkChart
