@{
    RootModule = 'PSWindex.psm1'
    ModuleVersion = '1.0.0'
    CompatiblePSEditions = @('Desktop', 'Core')
    GUID = 'dbf4a1cc-1234-abcd-9876-123456789abc'
    Author = 'Dailen Gunter'
    CompanyName = ''
    Copyright = '(c) 2026. All rights reserved.'
    Description = 'PSWindex: A Windows drive cleanup utility designed to clear caches, logs, and temp data. Inspired by logic from: https://community.spiceworks.com/t/full-windows-drive-cleanup-script/1011541'
    PowerShellVersion = '5.1'
    FunctionsToExport = @('Invoke-PSWindex', 'Start-PSWindex')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
    PrivateData = @{
        PSData = @{
            Tags = @('Cleanup', 'Optimization', 'RMM', 'DiskSpace')
            ProjectUri = 'https://github.com/DailenG/PSWindex'
            LicenseUri = 'https://github.com/DailenG/PSWindex/blob/main/LICENSE'
        }
    }
}
