$ErrorActionPreference = 'Stop'
$modulePath = Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\blender-file-association\BlendAssociation.psm1'
Import-Module $modulePath -Force -DisableNameChecking
& (Get-Module BlendAssociation) {
    $ErrorActionPreference = 'Stop'
    $name = 'DotfilesBlendTests_' + [Guid]::NewGuid().ToString('N')
    $folder = Join-Path ([IO.Path]::GetTempPath()) $name
    New-Item -ItemType Directory -Path $folder | Out-Null
    $root = [Microsoft.Win32.RegistryKey]::OpenBaseKey('CurrentUser', 'Registry64')
    $testPath = 'Software\' + $name
    $test = $root.CreateSubKey($testPath)
    $context = @{ Roots = @{ HKCU = $test.CreateSubKey('User'); HKLM = $test.CreateSubKey('Machine') }; BackedUp = @{} }
    # All operations below use the isolated roots. Never export production keys.
    function Backup-BlendKey($Context, $Hive, $Path) { $Context.BackedUp["$Hive\$Path"] = $true }
    function Set-TestValue($Hive, $Path, $Name, $Value) {
        $key = $context.Roots[$Hive].CreateSubKey($Path)
        try { $key.SetValue($Name, $Value) } finally { $key.Dispose() }
    }
    function Register-Test($Hive, $Id, $Exe) {
        Set-TestValue $Hive "Software\Classes\$Id\shell\open\command" '' ('"' + $Exe + '" "%1"')
        Set-TestValue $Hive 'Software\Classes\.blend' '' $Id
    }
    function Has-TestKey($Hive, $Path) {
        $key = $context.Roots[$Hive].OpenSubKey($Path)
        if (-not $key) { return $false }; $key.Dispose(); return $true
    }
    function Assert($Condition, $Message) { if (-not $Condition) { throw $Message }; Write-Output "PASS: $Message" }
    $exeA = Join-Path $folder 'build-A.exe'; $exeB = Join-Path $folder 'build-B.exe'
    Set-Content -LiteralPath $exeA -Value 'test fixture, never executed'
    Set-Content -LiteralPath $exeB -Value 'test fixture, never executed'
    $history = 'Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.blend'
    try {
        Register-Test 'HKLM' 'blender.5.2' $exeA
        Register-Test 'HKCU' 'blender.5.2' $exeB
        Set-TestValue 'HKCU' "$history\UserChoice" 'ProgId' 'blender.5.2'
        $choice = $context.Roots.HKCU.OpenSubKey("$history\UserChoice", $true)
        try {
            $acl = $choice.GetAccessControl()
            $rule = New-Object Security.AccessControl.RegistryAccessRule([Security.Principal.WindowsIdentity]::GetCurrent().User, 'SetValue', 'Deny')
            $acl.AddAccessRule($rule); $choice.SetAccessControl($acl)
        } finally { $choice.Dispose() }
        Repair-BlendRegistry $context 'blender.5.2'
        Assert (-not (Has-TestKey 'HKCU' "$history\UserChoice")) 'Native deletion handles normal UserChoice Deny SetValue without changing ACLs'
        Assert (-not (Has-TestKey 'HKCU' 'Software\Classes\blender.5.2')) 'Conflicting per-user class is removed'
        Assert ($null -eq (Read-BlendValue $context 'HKCU' 'Software\Classes\.blend')) 'Per-user extension default is removed'
        Assert ((Get-BlendAssociationStatus $context).Ready) 'The explicitly registered all-users build is ready'
        Assert ($context.BackedUp.ContainsKey("HKCU\$history\UserChoice")) 'UserChoice deletion requests a prior backup'

        Set-TestValue 'HKLM' 'Software\Classes\.blend\OpenWithProgids' 'blender.4.0' ''
        Assert (-not (Get-BlendAssociationStatus $context).Ready) 'Status detects a ghost recommendation even when its class is already missing'
        Repair-BlendRegistry $context 'blender.5.2'
        Assert ((Get-BlendAssociationStatus $context).Ready) 'Repair removes the orphan recommendation'

        Register-Test 'HKLM' 'blender.5.2' $exeB
        Repair-BlendRegistry $context 'blender.5.2'
        Assert ((Get-BlendAssociationStatus $context).Executable -eq $exeB) 'A corrective patch uses the new registered executable'
        Register-Test 'HKLM' 'blender.5.3' $exeA
        Set-TestValue 'HKCU' "$history\UserChoice" 'ProgId' 'blender.5.2'
        Repair-BlendRegistry $context 'blender.5.3'
        Assert ((Get-BlendAssociationStatus $context).RegisteredId -eq 'blender.5.3') 'A different explicitly registered series is preserved'

        Register-Test 'HKLM' 'blender.4.5' (Join-Path $folder 'missing.exe')
        Set-TestValue 'HKLM' 'Software\Classes\.blend' '' 'blender.5.3'
        Set-TestValue 'HKLM' 'Software\Classes\.blend\OpenWithProgids' 'blender.4.5' ''
        Set-TestValue 'HKLM' 'Software\Classes\.blend\OpenWithProgids' 'blender.5.2' ''
        Set-TestValue 'HKCU' "$history\OpenWithList" 'a' 'Blender Launcher.exe'
        Set-TestValue 'HKCU' "$history\OpenWithList" 'b' 'blender.4.5'
        Set-TestValue 'HKCU' "$history\OpenWithList" 'c' 'other-editor.exe'
        Set-TestValue 'HKCU' "$history\OpenWithList" 'MRUList' 'abc'
        Repair-BlendRegistry $context 'blender.5.3'
        Assert (-not (Has-TestKey 'HKLM' 'Software\Classes\blender.4.5')) 'Removed installations do not leave version classes'
        Assert ($null -eq (Read-BlendValue $context 'HKLM' 'Software\Classes\.blend\OpenWithProgids' 'blender.4.5')) 'Dead recommendations are removed'
        Assert ($null -ne (Read-BlendValue $context 'HKLM' 'Software\Classes\.blend\OpenWithProgids' 'blender.5.2')) 'Other installed Blender registrations remain available'
        Assert ((Read-BlendValue $context 'HKCU' "$history\OpenWithList" 'MRUList') -eq 'c') 'Launcher and ghosts are removed while unrelated applications are preserved'
        Repair-BlendRegistry $context 'blender.5.3'
        Assert ((Get-BlendAssociationStatus $context).Ready) 'Repeated repair is idempotent'

        Set-TestValue 'HKCU' "$history\UserChoice" 'ProgId' 'blender.5.2'
        Remove-Item -LiteralPath $exeA
        $failed = $false
        try { Repair-BlendRegistry $context 'blender.5.3' } catch { $failed = $true }
        Assert $failed 'A missing newly registered executable aborts cleanup'
        Assert (Has-TestKey 'HKCU' "$history\UserChoice") 'Aborted repair preserves the old choice rather than selecting another build'
        Assert (-not (Get-BlendAssociationStatus $context).Ready) 'Read-only status detects broken registration'
    } finally {
        foreach ($key in $context.Roots.Values) { $key.Dispose() }
        $test.Dispose(); $root.DeleteSubKeyTree($testPath, $false); $root.Dispose()
        foreach ($file in @($exeA, $exeB)) { if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file } }
        Remove-Item -LiteralPath $folder
    }
}
