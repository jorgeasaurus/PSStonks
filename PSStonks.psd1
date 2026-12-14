@{
    ModuleVersion     = '1.0.0'
    GUID              = 'b7e4c1a2-6f58-4d3e-9a70-2c8f5e91d4ab'
    Author            = 'jorgeasaurus'
    Description       = 'Stock price charts in the terminal. A PowerShell port of ericm/stonks.'
    PowerShellVersion = '7.0'
    CompatiblePSEditions = @('Core')
    RootModule        = 'PSStonks.psm1'
    FunctionsToExport = @('Get-Stonk')
    AliasesToExport   = @('stonks', 'Show-StonkChart')
    CmdletsToExport   = @()
    VariablesToExport = @()
    PrivateData       = @{
        PSData = @{
            Tags       = @('stocks', 'finance', 'terminal', 'chart', 'GPL-3.0')
            ProjectUri = 'https://github.com/jorgeasaurus/PSStonks'
            # GPL-3.0, a port of https://github.com/ericm/stonks by ericm.
            LicenseUri = 'https://github.com/jorgeasaurus/PSStonks/blob/main/LICENSE'
        }
    }
}
