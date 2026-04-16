<#
.SYNOPSIS
    Cleans up various Windows caches, temporary folders, and logs.

.DESCRIPTION
    PSWindex is a Windows drive cleanup utility designed for RMM deployment.
    It clears temporary folders, Windows update caches, event logs, restore points, 
    and invokes Cleanmgr.exe automatically.
    
    Inspiration taken from: https://community.spiceworks.com/t/full-windows-drive-cleanup-script/1011541

.LINK
    https://community.spiceworks.com/t/full-windows-drive-cleanup-script/1011541
#>
function Invoke-PSWindex {
    [CmdletBinding(SupportsShouldProcess=$true)]
    param(
        [switch]$ClearTempFolders = $true,
        [switch]$ClearUpdateCache = $true,
        [switch]$RunCleanMgr = $true,
        [switch]$ClearEventLogs = $false,
        [switch]$ClearRestorePoints = $false,
        [switch]$ClearOrphanedProgramData = $false,
        [switch]$AuditRootFolders = $false,
        [switch]$AuditStaleUserProfiles = $false,
        [int]$StaleProfileDays = 14,
        [switch]$Interactive = $false
    )

    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $isAdmin) {
        Throw "Execution failed: Script requires elevated Administrator privileges."
    }

    if ($Interactive) {
        Write-Host "`n=== PSWindex Interactive Setup ===" -ForegroundColor Cyan
        $choices = @(
            [System.Management.Automation.Host.ChoiceDescription]::new("&Yes", "Enable this cleanup step.")
            [System.Management.Automation.Host.ChoiceDescription]::new("&No", "Skip this cleanup step.")
        )
        
        $ClearTempFolders = ($host.UI.PromptForChoice("Temporary Folders", "Clear OS/App Temp directories and Prefetch cache?", $choices, 0) -eq 0)
        $ClearUpdateCache = ($host.UI.PromptForChoice("Update Cache", "Stop services and dump SoftwareDistribution?", $choices, 0) -eq 0)
        $RunCleanMgr      = ($host.UI.PromptForChoice("CleanMgr", "Run native Windows CleanMgr.exe automatically?", $choices, 0) -eq 0)
        $ClearEventLogs   = ($host.UI.PromptForChoice("Event Logs", "Clear all Windows Event Logs completely?", $choices, 1) -eq 0)
        $ClearRestorePoints = ($host.UI.PromptForChoice("Restore Points", "Delete all existing VSS System Restore shadow copies?", $choices, 1) -eq 0)
        $ClearOrphanedProgramData = ($host.UI.PromptForChoice("Orphaned ProgramData", "Scan and securely remove uninstalled vendor ProgramData leftovers (e.g. Autodesk, Dell SupportAssist)?", $choices, 1) -eq 0)
        $AuditRootFolders = ($host.UI.PromptForChoice("Root Folders", "Scan C:\ for anomalous root folders (e.g. stray backups, OEM dumps) and propose removal?", $choices, 1) -eq 0)
        $AuditStaleUserProfiles = ($host.UI.PromptForChoice("User Profiles", "Scan and propose strict CIM-based removal of stale User Profiles older than $StaleProfileDays days?", $choices, 1) -eq 0)
        
        Write-Host "==================================`n" -ForegroundColor Cyan
    }
    if (-not $isAdmin) {
        Throw "Execution failed: Script requires elevated Administrator privileges."
    }

    # Structured for pristine JSON serialization for PowerBI/Telemetry
    $metrics = [ordered]@{
        StartTime    = (Get-Date).ToString("o")
        EndTime      = $null
        SpaceFreedGB = 0.0
        ErrorCount   = 0
        ErrorDetails = [System.Collections.Generic.List[string]]::new()
        AnomalousRootFolders = [System.Collections.Generic.List[string]]::new()
        StaleUserProfiles    = [System.Collections.Generic.List[string]]::new()
    }

    try {
        $diskBefore = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction Stop
        $spaceBeforeGB = $diskBefore.FreeSpace / 1GB
    } catch {
        Throw "Failed to query C: drive space using Get-CimInstance: $_"
    }

    if ($ClearTempFolders) {
        $targetPaths = @(
            "C:\Config.Msi", "C:\PerfLogs", "$env:windir\memory.dmp",
            "$env:windir\Temp\*", "$env:windir\minidump\*", "$env:windir\Prefetch\*",
            "C:\ProgramData\Microsoft\Windows\WER\*",
            "C:\Users\*\AppData\Local\Temp\*",
            "C:\Users\*\AppData\Local\Microsoft\Windows\WER\*",
            "C:\Users\*\AppData\Local\Microsoft\Windows\INetCache\*",
            "C:\Users\*\AppData\Local\Microsoft\Terminal Server Client\Cache\*"
        )

        foreach ($path in $targetPaths) {
            if ($PSCmdlet.ShouldProcess($path, "Remove File/Directory")) {
                try {
                    Remove-Item -Path $path -Recurse -Force -ErrorAction Stop
                } catch {
                    $metrics.ErrorCount++
                    $metrics.ErrorDetails.Add("Failed to remove path $path : $($_.Exception.Message)")
                    Write-Verbose "Locked or inaccessible path skipped: $path"
                }
            }
        }
    }

    if ($ClearUpdateCache) {
        if ($PSCmdlet.ShouldProcess("SoftwareDistribution", "Stop Services and Clear Update Cache")) {
            try {
                Stop-Service -Name wuauserv, bits, cryptsvc -Force -ErrorAction Stop
                
                Remove-Item -Path "$env:windir\SoftwareDistribution\*" -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -Path "$env:windir\Logs\CBS\*" -Recurse -Force -ErrorAction SilentlyContinue
                
                Start-Service -Name wuauserv, bits, cryptsvc -ErrorAction SilentlyContinue
            } catch {
                $metrics.ErrorCount++
                $metrics.ErrorDetails.Add("Failed to manage Update services: $($_.Exception.Message)")
                Write-Warning "Failed to clear Windows Update directories. Services may be locked."
            }
        }
    }

    if ($RunCleanMgr) {
        if ($PSCmdlet.ShouldProcess("Cleanmgr.exe", "Configure Registry and Execute Sagerun:13")) {
            $StateFlags = 'StateFlags0013'
            $regPaths = @(
                'Active Setup Temp Folders', 'BranchCache', 'Downloaded Program Files',
                'Internet Cache Files', 'Memory Dump Files', 'Previous Installations',
                'Recycle Bin', 'Service Pack Cleanup', 'Temporary Files',
                'Temporary Setup Files', 'Thumbnail Cache', 'Update Cleanup',
                'Windows Defender', 'Windows Error Reporting Archive Files'
            )

            $baseReg = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
            foreach ($key in $regPaths) {
                $fullPath = Join-Path -Path $baseReg -ChildPath $key
                if (Test-Path $fullPath) {
                    Set-ItemProperty -Path $fullPath -Name $StateFlags -Type DWORD -Value 2 -ErrorAction SilentlyContinue
                }
            }
            
            try {
                $process = Start-Process -FilePath "$env:windir\System32\cleanmgr.exe" -ArgumentList "/sagerun:13" -WindowStyle Hidden -Wait -PassThru -ErrorAction Stop
                if ($process) { $process.Dispose() }
            } catch {
                $metrics.ErrorCount++
                $metrics.ErrorDetails.Add("Failed to start cleanmgr.exe: $($_.Exception.Message)")
            }
        }
    }

    if ($ClearEventLogs) {
        if ($PSCmdlet.ShouldProcess("Windows Event Logs", "Clear All Records")) {
            Get-WinEvent -ListLog * -Force -ErrorAction SilentlyContinue | Where-Object RecordCount -gt 0 | ForEach-Object {
                try {
                    [System.Diagnostics.Eventing.Reader.EventLogSession]::GlobalSession.ClearLog($_.LogName)
                } catch {
                    $metrics.ErrorCount++
                    $metrics.ErrorDetails.Add("Failed to clear event log $($_.LogName): $($_.Exception.Message)")
                }
            }
        }
    }

    if ($ClearRestorePoints) {
        if ($PSCmdlet.ShouldProcess("System Restore", "Delete All Restore Points")) {
            try {
                Disable-ComputerRestore -Drive "C:\" -ErrorAction Stop
                Enable-ComputerRestore -Drive "C:\" -ErrorAction Stop
                
                $process = Start-Process -FilePath "vssadmin.exe" -ArgumentList "delete shadows /for=c: /all /quiet" -WindowStyle Hidden -Wait -PassThru -ErrorAction SilentlyContinue
                if ($process) { $process.Dispose() }
            } catch {
                $metrics.ErrorCount++
                $metrics.ErrorDetails.Add("Failed to manipulate restore points: $($_.Exception.Message)")
            }
        }
    }

    if ($ClearOrphanedProgramData) {
        if ($PSCmdlet.ShouldProcess("ProgramData", "Scan and Remove Orphaned Application Data")) {
            # Safely fetch all installed software names and publishers
            $uninstallKeys = @(
                "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
                "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
                "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
            )
            
            $installedSoftware = Get-ItemProperty $uninstallKeys -ErrorAction SilentlyContinue | 
                Select-Object DisplayName, Publisher | 
                Where-Object { $_.DisplayName -ne $null }
            
            # Create a single searchable string of all DisplayNames and Publishers
            $installedString = ($installedSoftware | ForEach-Object { "$($_.DisplayName) $($_.Publisher)" }) -join " "

            <# 
               ORPHANED DIRECTORY LOGIC:
               --------------------------------------------------------------------------------------------------
               This dictionary acts as a semi-intelligent filter to reliably prevent deleting active app data.
               The Left Side (Key) represents the directory we WANT to delete if it's abandoned.
               The Right Side (Value) represents the required "Keywords".
               
               If AT LEAST ONE keyword is found among the system's installed registry keys, the folder represents 
               an active application and we skip deletion safely. 
               If NO keywords are found anywhere in `$installedString`, the vendor's software is objectively 
               missing from the system and it is safe to remove the folder.
            #>
            $OrphanMappings = @{
                "$env:ProgramData\Autodesk" = @("Autodesk", "AutoCAD", "Revit", "Maya")
                "$env:ProgramData\Dell\SARemediation" = @("SupportAssist", "Dell Update")
                "$env:ProgramData\Adobe" = @("Adobe", "Creative Cloud", "Acrobat", "Lightroom")
                "$env:ProgramData\TechSmith" = @("TechSmith", "Snagit", "Camtasia")
                "$env:ProgramData\TeamViewer" = @("TeamViewer")
            }

            foreach ($dir in $OrphanMappings.Keys) {
                if (Test-Path $dir) {
                    $keywords = $OrphanMappings[$dir]
                    $isInstalled = $false
                    
                    foreach ($keyword in $keywords) {
                        # Exact literal substring match requirement inside the big string
                        if ($installedString -match [regex]::Escape($keyword)) {
                            $isInstalled = $true
                            break
                        }
                    }

                    if (-not $isInstalled) {
                        if ($PSCmdlet.ShouldProcess($dir, "Remove Orphaned ProgramData Directory")) {
                            try {
                                Remove-Item -Path $dir -Recurse -Force -ErrorAction Stop
                            } catch {
                                $metrics.ErrorCount++
                                $metrics.ErrorDetails.Add("Failed to remove orphaned ProgramData dir $dir : $($_.Exception.Message)")
                            }
                        }
                    }
                }
            }
        }
    }

    if ($AuditRootFolders) {
        if ($PSCmdlet.ShouldProcess("C:\ Root Anomalies", "Scan for non-standard root level directories")) {
            # Base Windows Installation standard root folders plus common system caches
            $StandardRootFolders = @(
                "PerfLogs", "Program Files", "Program Files (x86)", "ProgramData",
                "Users", "Windows", "Recovery", "System Volume Information",
                "`$Recycle.Bin", "Documents and Settings", "Temp", "Intel", "Dell",
                "SWSetup", "Drivers", "OEM", "MSOCache", "AMD", "NVIDIA"
            )

            $rootItems = Get-ChildItem -Path "C:\" -Directory -Force -ErrorAction SilentlyContinue
            foreach ($folder in $rootItems) {
                if ($folder.Name -notin $StandardRootFolders) {
                    $metrics.AnomalousRootFolders.Add($folder.FullName)
                    
                    if ($Interactive) {
                        $deleteChoices = @(
                            [System.Management.Automation.Host.ChoiceDescription]::new("&Yes", "Delete this unknown folder permanently.")
                            [System.Management.Automation.Host.ChoiceDescription]::new("&No", "Keep this folder safe.")
                        )
                        $prompt = "Found anomalous root folder: $($folder.FullName). Delete it?"
                        if ($host.UI.PromptForChoice("Delete Anomalous Folder", $prompt, $deleteChoices, 1) -eq 0) {
                            try {
                                Remove-Item -Path $folder.FullName -Recurse -Force -ErrorAction Stop
                            } catch {
                                $metrics.ErrorCount++
                                $metrics.ErrorDetails.Add("Failed to remove anomalous root folder $($folder.FullName) : $($_.Exception.Message)")
                            }
                        }
                    } else {
                        Write-Warning "Anomalous root folder proposed for removal: $($folder.FullName)"
                    }
                }
            }
        }
    }

    if ($AuditStaleUserProfiles) {
        if ($PSCmdlet.ShouldProcess("Win32_UserProfile", "Scan for Stale User Profiles")) {
            $staleDate = (Get-Date).AddDays(-$StaleProfileDays)
            # Find profiles that are NOT special (System/Network Service/LocalService) and NOT currently loaded
            $profiles = Get-CimInstance -ClassName Win32_UserProfile -Filter "Special = False AND Loaded = False" -ErrorAction SilentlyContinue | 
                Where-Object { $_.LastUseTime -ne $null -and $_.LastUseTime -lt $staleDate }

            foreach ($profile in $profiles) {
                # Get username from LocalPath, e.g. C:\Users\JohnDoe -> JohnDoe
                $profileName = Split-Path $profile.LocalPath -Leaf
                $metrics.StaleUserProfiles.Add($profileName)

                if ($Interactive) {
                    $profileChoices = @(
                        [System.Management.Automation.Host.ChoiceDescription]::new("&Yes", "Permanently delete this user profile and its registry keys via CIM.")
                        [System.Management.Automation.Host.ChoiceDescription]::new("&No", "Keep this profile.")
                    )
                    $prompt = "Found stale profile '$profileName' (Last used: $($profile.LastUseTime.ToShortDateString())). Delete it properly?"
                    if ($host.UI.PromptForChoice("Delete User Profile", $prompt, $profileChoices, 1) -eq 0) {
                        try {
                            $profile | Remove-CimInstance -ErrorAction Stop
                        } catch {
                            $metrics.ErrorCount++
                            $metrics.ErrorDetails.Add("Failed to properly remove user profile '$profileName' : $($_.Exception.Message)")
                        }
                    }
                } else {
                    Write-Warning "Stale user profile proposed for removal: $profileName (Last used: $($profile.LastUseTime.ToShortDateString()))"
                }
            }
        }
    }

    $metrics.EndTime = (Get-Date).ToString("o")
    
    try {
        $diskAfter = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction Stop
        $spaceAfterGB = $diskAfter.FreeSpace / 1GB
        $metrics.SpaceFreedGB = [math]::Round(($spaceAfterGB - $spaceBeforeGB), 2)
    } catch {
        $metrics.ErrorCount++
        $metrics.ErrorDetails.Add("Failed to query C: drive space at end of script: $($_.Exception.Message)")
    }

    # Dispose of CIM handles gracefully
    if ($diskBefore) { $diskBefore.Dispose() }
    if ($diskAfter) { $diskAfter.Dispose() }

    # Return a strongly typed tracking payload
    return [PSCustomObject]$metrics
}

function Start-PSWindex {
    <#
    .SYNOPSIS
        Alias wrapper to start PSWindex in full Interactive mode.
    .DESCRIPTION
        This functionally acts as an alias, invoking `Invoke-PSWindex -Interactive` so
        technicians can trigger the wizard via a simple Start verb.
    #>
    [CmdletBinding()]
    param()
    
    Invoke-PSWindex -Interactive
}

Export-ModuleMember -Function Invoke-PSWindex, Start-PSWindex
