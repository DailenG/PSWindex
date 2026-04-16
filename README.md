# PSWindex: Advanced Windows Drive Cleanup 🧹
**Version:** 1.0.0
**Author:** Dailen Gunter

*Attribution: Core cleanup inspiration logic sourced from [Spiceworks Community Thread 1011541](https://community.spiceworks.com/t/full-windows-drive-cleanup-script/1011541).*

`PSWindex` is a specialized, production-ready PowerShell module crafted for MSPs and centralized RMM (Remote Monitoring & Management) platforms. It serves as a unified suite to execute comprehensive, targeted structural cleanup loops against Windows instances—optimizing C: space, stripping outdated logs, and securing system resources, without impacting active user setups.

---

## 🚀 Key Features
* **Telemetry Optimized**: Exits cleanly by spitting out a perfectly mapped JSON-ready `[PSCustomObject]` exposing `StartTime`, `SpaceFreedGB`, `ErrorCount`, and `ErrorDetails`—suitable for automated PowerBI dashboards.
* **Intelligent ProgramData Sweeping**: Identifies commonly orphaned giant `ProgramData` directories (such as Autodesk or Dell SupportAssist caches) and programmatically checks modern registry properties to guarantee safety against accidental live-application destruction.
* **Modular Interactive Menus**: Supports an interactive invocation designed for Tier-1 engineering to trigger explicitly, simplifying usage for technicians unaware of its backend flags.

---

## 🛠️ Usage & Parameters

By default, executing `$result = Invoke-PSWindex` will invoke `ClearTempFolders`, `ClearUpdateCache`, and `RunCleanMgr`. More aggressive steps require flags.

```powershell
Invoke-PSWindex [-ClearTempFolders] [-ClearUpdateCache] [-RunCleanMgr] [-ClearEventLogs] [-ClearRestorePoints] [-ClearOrphanedProgramData] [-Interactive]
```

### 💻 Interactive Mode
For manual invocations, append `-Interactive`. This launches a CLI interface explicitly querying you what you wish to wipe, ensuring you have fine-grained control:
```powershell
Invoke-PSWindex -Interactive
```
*You will be prompted via Y/N prompts using native `$Host.UI.PromptForChoice` to allow strict navigation and execution.*

---

## 🔍 How Orphaned ProgramData Cleanup Works

Using the `-ClearOrphanedProgramData` parameter attempts to clean heavy directories located in `C:\ProgramData` that fail to clean themselves after an uninstall.

If you blindly run `Remove-Item` against `ProgramData\Autodesk` looking for the exact software keyword, you risk deleting functional configurations for sister software.

**The PSWindex Solution**:
1. **Extraction**: The script reaches into `HKLM` and `HKCU` to assemble a master string representing the `DisplayName` and `Publisher` of **every currently installed piece of software.**
2. **The Mapping Dictionary**: We maintain an internal hashtable. It points a Directory Path (like `$env:ProgramData\Autodesk`) toward an array of critical keywords (like `"Autodesk", "AutoCAD", "Revit"`).
3. **Execution**: If **zero** of those keywords appear in the master string, PSWindex assumes with supreme confidence that the directory is orphaned. If even one keyword is present natively, the script skips the deletion phase transparently.

> [!TIP]
> **Expandable Map**: You can manually patch `PSWindex.psm1`'s `$OrphanMappings` locally. All you need to do is provide the directory root and the matching Registry string expected to legitimize it!
