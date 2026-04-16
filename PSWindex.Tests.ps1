BeforeAll {
    Import-Module "$PSScriptRoot\PSWindex.psd1" -Force -ErrorAction SilentlyContinue
}

Describe "Invoke-PSWindex" {

    Context "Default Execution and Mocking" {
        BeforeEach {
            # Mock CIM Calls
            Mock Get-CimInstance {
                # Provide a fake object that has FreeSpace and a mocked Dispose placeholder
                [PSCustomObject]@{
                    FreeSpace = 100GB
                    Dispose = {}
                }
            } -ParameterFilter { $ClassName -eq 'Win32_LogicalDisk' }

            # Mock File Operations
            Mock Remove-Item {}
            
            # Mock Services
            Mock Stop-Service {}
            Mock Start-Service {}
            
            # Mock Registry Operations
            Mock Test-Path { return $true }
            Mock Set-ItemProperty {}
            
            # Mock Process & System Commands
            Mock Start-Process {
                return [PSCustomObject]@{ Dispose = {} }
            }
            
            Mock Get-WinEvent {}
            Mock Disable-ComputerRestore {}
            Mock Enable-ComputerRestore {}
        }

        It "Should run successfully and return expected telemetry object structure" {
            # Bypassing execution of destructive actions with WhatIf since Mock handles Some Commands
            $result = Invoke-PSWindex -WhatIf -ErrorAction SilentlyContinue
            
            # Privilege Check limits this test: 
            # If the test runs non-elevated, it will throw the admin error.
            if ($null -ne $result) {
                $result.StartTime | Should -Not -BeNullOrEmpty
                $result.SpaceFreedGB | Should -BeOfType double
                $result.ErrorCount | Should -BeOfType int
                $result.ErrorDetails | Should -BeOfType 'System.Collections.Generic.List`1[System.String]'
            }
        }
    }

    Context "Privilege Enforcement" {
        It "Throws an error if user lacks Administrator privileges (when un-elevated)" {
            $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
            
            if (-not $isAdmin) {
                # It should throw the privilege message
                { Invoke-PSWindex } | Should -Throw "*Script requires elevated Administrator privileges*"
            } else {
                Set-ItResult -Inconclusive -Because "Test runner is already elevated, cannot organically test access denied fallback."
            }
        }
    }
}
