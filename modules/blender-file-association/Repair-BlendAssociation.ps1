[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
    [string]$BlenderPath,
    [switch]$Check,
    [string]$BackupDirectory = (Join-Path $env:LOCALAPPDATA ('BlenderAssociationBackups\' + (Get-Date -Format 'yyyyMMdd-HHmmssfff')))
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'BlendAssociation.psm1') -Force -DisableNameChecking
$context = New-BlendContext -BackupDirectory $BackupDirectory
try {
    if ($Check) {
        $status = Get-BlendAssociationStatus $context
        $status | Format-List
        if ($status.Ready) { exit 0 } else { exit 1 }
    }
    if (-not $BlenderPath) { throw 'Indiquer -BlenderPath avec le dossier ou le blender.exe explicitement choisi.' }
    $exe = (Resolve-Path -LiteralPath $BlenderPath -ErrorAction Stop).ProviderPath
    if (Test-Path -LiteralPath $exe -PathType Container) { $exe = Join-Path $exe 'blender.exe' }
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf) -or [IO.Path]::GetFileName($exe) -ine 'blender.exe') { throw 'Le chemin doit désigner un blender.exe existant.' }
    if (-not $PSCmdlet.ShouldProcess($exe, 'Enregistrer pour tous les utilisateurs puis sauvegarder et nettoyer les associations .blend périmées et concurrentes du compte courant')) { return }
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Ouvrir PowerShell en administrateur avec le compte Windows habituel, pas avec un autre compte.' }
    # Back up before native registration changes the extension or target class.
    Backup-BlendKey $context 'HKLM' 'Software\Classes\.blend'
    $versionOutput = & $exe --version
    if ($LASTEXITCODE -ne 0 -or ($versionOutput -join "`n") -notmatch '(?m)^Blender (\d+)\.(\d+)') { throw 'Version Blender non reconnue.' }
    $targetId = 'blender.' + $Matches[1] + '.' + $Matches[2]
    Backup-BlendKey $context 'HKLM' "Software\Classes\$targetId"
    & $exe --register-allusers
    if ($LASTEXITCODE -ne 0) { throw "Échec de l'enregistrement natif : $LASTEXITCODE" }
    $id = [string](Read-BlendValue $context 'HKLM' 'Software\Classes\.blend')
    $registeredExe = Get-BlendExecutable (Get-BlendCommand $context $id 'HKLM')
    if ($id -ne $targetId -or [IO.Path]::GetDirectoryName($registeredExe) -ine [IO.Path]::GetDirectoryName($exe)) { throw 'Le build choisi ne correspond pas au nouvel enregistrement ; nettoyage annulé.' }
    Repair-BlendRegistry $context $id
    [DotfilesBlendNative]::Refresh()
    $status = Get-BlendAssociationStatus $context
    if (-not $status.Ready) { $status | Format-List; throw 'La vérification finale a échoué.' }
    Write-Output "Association native restaurée : $($status.Executable)"
    Write-Output "Sauvegardes : $BackupDirectory"
} finally { foreach ($root in $context.Roots.Values) { $root.Dispose() } }
