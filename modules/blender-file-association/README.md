# Double-clic Blender sous Windows

Restaure l'ouverture directe des `.blend` avec **le build explicitement choisi**,
en utilisant l'enregistrement natif de Blender pour tous les utilisateurs.
Nettoie ensuite les références Blender qui pointent vers des exécutables absents
et les anciennes priorités du compte courant qui masquent cet enregistrement.

Ce module est **manuel et Windows uniquement**. `dotctl` cible Linux : il présente
la documentation, mais son bouton Appliquer refuse cette opération plutôt que
de déclarer une réparation Windows effectuée. Aucun paquet AUR n'est nécessaire.
Le module Linux du Launcher reste [`app-blender`](../app-blender/).

## Utilisation et restauration

Ouvrir **PowerShell administrateur avec son compte habituel**. Une élévation avec
un autre compte nettoierait les préférences de cet autre compte. Choisir le
dossier du build dans Blender Launcher avec « Show Folder », sans conserver
un chemin d'exemple ou sélectionner automatiquement le plus récent.

Depuis la racine du dépôt :

```powershell
$build = Read-Host 'Dossier du build Blender à enregistrer'
# Aperçu, sans modification ni lancement de Blender :
& .\modules\blender-file-association\Repair-BlendAssociation.ps1 -BlenderPath $build -WhatIf
# Enregistrement natif et réparation ponctuelle :
& .\modules\blender-file-association\Repair-BlendAssociation.ps1 -BlenderPath $build
# Vérification seule, sans droits administrateur nécessaires (0 = à jour) :
& .\modules\blender-file-association\Repair-BlendAssociation.ps1 -Check
```

Le chemin peut aussi désigner directement `blender.exe`. Si la politique
d'exécution bloque le script, utiliser pour cette commande uniquement :

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\modules\blender-file-association\Repair-BlendAssociation.ps1 -BlenderPath $build
```

La réparation utilise `blender.exe --register-allusers`, vérifie que le chemin
enregistré appartient au build choisi, enlève sa commande concurrente dans HKCU,
la valeur personnelle `.blend` et `UserChoice`, puis nettoie les anciennes
classes Blender et les propositions périmées. Elle retire aussi le sélecteur
`.blend` de Blender Launcher. Les autres applications et les versions Blender
encore installées sont préservées.

`blender-launcher.exe` **dans le dossier d'un build Blender** est le petit
exécutable fourni par Blender. Il est distinct de l'application de gestion
`Blender Launcher.exe` : son utilisation par l'enregistrement natif ne lance
pas le sélecteur de versions du Launcher.

Les clés existantes sont exportées **avant leur modification**, dans
`%LOCALAPPDATA%\BlenderAssociationBackups\<date>`. Aucun chemin propre à une
machine ni aucune sauvegarde du registre ne doit être ajouté au dépôt public.
Pour restaurer une clé sauvegardée, importer son `.reg` avec les droits adaptés.
Un ancien `UserChoice` contient un hash Windows : rétablir un ancien choix via
les paramètres Applications par défaut, pas en réimportant son hash périmé.
Pour changer de Blender, réappliquer avec le nouveau chemin.

## Limites

Cette réparation n'installe **aucun service, tâche planifiée ou suivi permanent**.
Elle ne modifie pas les permissions du registre et ne fabrique pas de hash
`UserChoice`. Elle ne garde pas les anciens builds pour masquer le problème.

Le Launcher peut encore supprimer un build sans transférer son enregistrement
vers le patch suivant. Tant que ce défaut n'est pas corrigé en amont, réappliquer
la réparation si une mise à jour casse le double-clic. Il s'agit d'une procédure
reproductible, pas d'une garantie que le défaut du Launcher a été corrigé.

## Vérification du code

```powershell
powershell.exe -NoProfile -File .\tests\test_blender_file_association.ps1
```

Les tests utilisent une branche temporaire isolée de HKCU et des fichiers
factices qui ne sont jamais exécutés. Ils ne modifient pas les associations
réelles du poste et ne demandent pas les droits administrateur.
