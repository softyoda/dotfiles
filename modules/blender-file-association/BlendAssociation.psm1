Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'
if (-not ('DotfilesBlendNative' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class DotfilesBlendNative {
 [DllImport("advapi32.dll", CharSet=CharSet.Unicode)] public static extern int RegDeleteKeyEx(SafeRegistryHandle key,string subkey,uint view,uint reserved);
 [DllImport("shell32.dll")] static extern void SHChangeNotify(uint id,uint flags,IntPtr a,IntPtr b);
 public static void Refresh() { SHChangeNotify(0x08000000,0,IntPtr.Zero,IntPtr.Zero); }
}
'@
}

function New-BlendContext {
    param([string]$BackupDirectory)
    return @{
        Roots = @{
            HKCU = [Microsoft.Win32.RegistryKey]::OpenBaseKey('CurrentUser', 'Registry64')
            HKLM = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', 'Registry64')
        }
        BackupDirectory = $BackupDirectory
        BackedUp = @{}
    }
}

function Read-BlendValue($Context, $Hive, $Path, $Name = '') {
    $key = $Context.Roots[$Hive].OpenSubKey($Path)
    if (-not $key) { return $null }
    try { return $key.GetValue($Name, $null) } finally { $key.Dispose() }
}

function Backup-BlendKey($Context, $Hive, $Path) {
    $native = "$Hive\$Path"
    if ($Context.BackedUp.ContainsKey($native)) { return }
    $key = $Context.Roots[$Hive].OpenSubKey($Path)
    if (-not $key) { return }
    $key.Dispose()
    if (-not $Context.BackupDirectory) { throw 'Un dossier de sauvegarde est obligatoire.' }
    New-Item -ItemType Directory -Path $Context.BackupDirectory -Force | Out-Null
    $file = Join-Path $Context.BackupDirectory ($native.Replace('\', '_') + '.reg')
    & "$env:SystemRoot\System32\reg.exe" export $native $file /y | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Sauvegarde impossible : $native" }
    $Context.BackedUp[$native] = $true
}

function Remove-BlendKey($Context, $Hive, $Path) {
    $key = $Context.Roots[$Hive].OpenSubKey($Path)
    if (-not $key) { return }
    $key.Dispose()
    Backup-BlendKey $Context $Hive $Path
    if ($Path -eq 'Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.blend\UserChoice') {
        # RegDeleteTree needs SetValue, denied by the normal UserChoice ACL.
        # Delete the leaf with Delete rights instead; never alter ACLs or forge hashes.
        $result = [DotfilesBlendNative]::RegDeleteKeyEx($Context.Roots[$Hive].Handle, $Path, 256, 0)
        if ($result -ne 0) { throw "Suppression UserChoice impossible : $result" }
    } else { $Context.Roots[$Hive].DeleteSubKeyTree($Path, $false) }
}

function Remove-BlendValue($Context, $Hive, $Path, $Name) {
    $key = $Context.Roots[$Hive].OpenSubKey($Path)
    if (-not $key) { return }
    try { $exists = $key.GetValueNames() -contains $Name } finally { $key.Dispose() }
    if (-not $exists) { return }
    Backup-BlendKey $Context $Hive $Path
    $key = $Context.Roots[$Hive].OpenSubKey($Path, $true)
    try { $key.DeleteValue($Name, $false) } finally { $key.Dispose() }
}

function Get-BlendCommand($Context, $Id, $Hive = '') {
    $path = "Software\Classes\$Id\shell\open\command"
    if ($Hive) { return [string](Read-BlendValue $Context $Hive $path) }
    $command = [string](Read-BlendValue $Context 'HKCU' $path)
    if (-not $command) { $command = [string](Read-BlendValue $Context 'HKLM' $path) }
    return $command
}

function Get-BlendExecutable([string]$Command) {
    if ($Command -match '^\s*"([^"]+)"') { return [Environment]::ExpandEnvironmentVariables($Matches[1]) }
    if ($Command -match '^\s*(\S+\.exe)(?:\s|$)') { return [Environment]::ExpandEnvironmentVariables($Matches[1]) }
    return ''
}

function Test-BlendCommand([string]$Command) {
    $exe = Get-BlendExecutable $Command
    return ($exe -ne '' -and [IO.File]::Exists($exe))
}

function Get-DeadBlendClasses($Context) {
    foreach ($hive in @('HKCU', 'HKLM')) {
        $classes = $Context.Roots[$hive].OpenSubKey('Software\Classes')
        if (-not $classes) { continue }
        try { $ids = @($classes.GetSubKeyNames() | Where-Object { $_ -match '^blender\.\d+\.\d+$' -or $_ -eq 'blendfile' }) }
        finally { $classes.Dispose() }
        $ids += @('Applications\blender.exe', 'Applications\blender-launcher.exe')
        foreach ($id in $ids) {
            $command = Get-BlendCommand $Context $id $hive
            if ($command -and -not (Test-BlendCommand $command)) {
                [pscustomobject]@{ Hive = $hive; Id = $id }
            }
        }
    }
}

function Get-DeadBlendRecommendations($Context) {
    $history = 'Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.blend'
    foreach ($spec in @(@('HKCU', 'Software\Classes\.blend\OpenWithProgids'), @('HKLM', 'Software\Classes\.blend\OpenWithProgids'), @('HKCU', "$history\OpenWithProgids"))) {
        $hive = $spec[0]; $path = $spec[1]; $key = $Context.Roots[$hive].OpenSubKey($path)
        if (-not $key) { continue }
        try { $ids = @($key.GetValueNames()) } finally { $key.Dispose() }
        foreach ($id in $ids) {
            if ($id -eq 'blenderlauncherv2.blend' -or ($id -match '^(blender\.\d+\.\d+|blendfile)$' -and -not (Test-BlendCommand (Get-BlendCommand $Context $id)))) {
                [pscustomobject]@{ Hive = $hive; Path = $path; Id = $id }
            }
        }
    }
}

function Repair-BlendRegistry($Context, [string]$RegisteredId) {
    $classes = 'Software\Classes'
    $history = 'Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.blend'
    if ($RegisteredId -notmatch '^blender\.\d+\.\d+$' -or -not (Test-BlendCommand (Get-BlendCommand $Context $RegisteredId 'HKLM'))) {
        throw 'Enregistrement natif pour tous les utilisateurs absent ou invalide ; nettoyage annulé.'
    }
    # Keep the new machine registration; remove only its competing user override.
    Remove-BlendKey $Context 'HKCU' "$classes\$RegisteredId"
    Remove-BlendValue $Context 'HKCU' "$classes\.blend" ''
    Remove-BlendKey $Context 'HKCU' "$history\UserChoice"
    foreach ($entry in @(Get-DeadBlendClasses $Context)) {
        Remove-BlendKey $Context $entry.Hive "$classes\$($entry.Id)"
    }
    foreach ($hive in @('HKCU', 'HKLM')) {
        # This class belongs to the external launcher's .blend picker only.
        Remove-BlendKey $Context $hive "$classes\blenderlauncherv2.blend"
    }
    foreach ($entry in @(Get-DeadBlendRecommendations $Context)) {
        Remove-BlendValue $Context $entry.Hive $entry.Path $entry.Id
    }
    # Blender-related history only: preserve unrelated valid Open With choices.
    $path = "$history\OpenWithList"; $key = $Context.Roots.HKCU.OpenSubKey($path)
    if ($key) {
        try {
            $entries = @($key.GetValueNames() | Where-Object { $_ -ne 'MRUList' } | ForEach-Object { [pscustomobject]@{ Name = $_; Value = [string]$key.GetValue($_) } })
            $mru = [string]$key.GetValue('MRUList', '')
        } finally { $key.Dispose() }
        foreach ($entry in $entries) {
            $id = $entry.Value; $remove = $id -match '^(Blender Launcher\.exe|blenderlauncherv2\.blend)$'
            if ($id -match '^blender\.\d+\.\d+$') { $remove = -not (Test-BlendCommand (Get-BlendCommand $Context $id)) }
            elseif ($id -match '^blender(?:-launcher)?\.exe$') { $remove = -not (Test-BlendCommand (Get-BlendCommand $Context "Applications\$id")) }
            if ($remove) { Remove-BlendValue $Context 'HKCU' $path $entry.Name; $mru = $mru.Replace($entry.Name, '') }
        }
        if ($mru -cne [string](Read-BlendValue $Context 'HKCU' $path 'MRUList')) {
            $key = $Context.Roots.HKCU.OpenSubKey($path, $true)
            try { $key.SetValue('MRUList', $mru) } finally { $key.Dispose() }
        }
    }
}

function Get-BlendAssociationStatus($Context) {
    $id = [string](Read-BlendValue $Context 'HKLM' 'Software\Classes\.blend')
    $command = Get-BlendCommand $Context $id 'HKLM'
    $personalId = Read-BlendValue $Context 'HKCU' 'Software\Classes\.blend'
    $choice = Read-BlendValue $Context 'HKCU' 'Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.blend\UserChoice' 'ProgId'
    $override = if ($id) { Get-BlendCommand $Context $id 'HKCU' } else { '' }
    $dead = @(Get-DeadBlendClasses $Context)
    $recommendations = @(Get-DeadBlendRecommendations $Context)
    [pscustomobject]@{
        Ready = ($id -match '^blender\.\d+\.\d+$' -and (Test-BlendCommand $command) -and -not $personalId -and -not $choice -and -not $override -and $dead.Count -eq 0 -and $recommendations.Count -eq 0)
        RegisteredId = $id
        Executable = Get-BlendExecutable $command
        PersonalDefault = $personalId
        UserChoice = $choice
        PersonalCommand = $override
        DeadClasses = $dead
        DeadRecommendations = $recommendations
    }
}

Export-ModuleMember -Function New-BlendContext, Backup-BlendKey, Read-BlendValue, Get-BlendCommand, Get-BlendExecutable, Repair-BlendRegistry, Get-BlendAssociationStatus
