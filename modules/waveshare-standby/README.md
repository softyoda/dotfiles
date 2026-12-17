# Écran rond Waveshare WS050R • veille et réveil tactile

Sur ce montage, un seul câble USB alimente la dalle et transporte le tactile.
Le HDMI fournit l’image. Pour retrouver le fonctionnement après une réinstallation,
il faut restaurer **trois éléments distincts**.

| Élément | Rôle | Où le retrouver |
| --- | --- | --- |
| Linux Rond | Réveille KWin au premier toucher | [Dépôt épinglé par round-screen](../round-screen/upstream.env), script `scripts/install-touch-wakeup.sh` |
| Session Plasma | Demande 0 % avant la veille, puis 80 % au réveil | [Service utilisateur](files/waveshare-idle.service) et [code](files/standby.cpp) |
| Accès matériel | Accepte seulement les deux réglages et un contrôle de disponibilité | [Service système](files/waveshare-standby.service), [socket](files/waveshare-standby.socket) et [contrôleur](files/controller.py) |

Le nom d’hôte et le compte autorisé restent dans le profil privé de la machine.
Ce module suppose Plasma Wayland, un WS050R en HDMI et un contrôleur tactile
Waveshare compatible. Ne pas l’appliquer à tous les écrans de la marque.

## Pourquoi cette configuration

Sur le 5 pouces 1080 × 1080 testé, l’image était stable en fonctionnement.
En veille HDMI classique, l’écran émettait des flashs toutes les une à deux
secondes. Débrancher physiquement le HDMI les supprimait. Ni l’arrêt de la
surveillance DDC ni une déconnexion logique du connecteur par le noyau n’ont
reproduit cet effet. La cause électrique reste inconnue.

La séquence testée sans flash visible a été la suivante.

1. Après **298 secondes** d’inactivité, le service vérifie que PowerDevil
   autorise le changement d’état de l’écran, puis demande 0 % par USB.
   Au lancement du service, il attend une première reprise d’activité pour
   synchroniser son minuteur avec KDE. Avant celle-ci, il suit uniquement
   la veille HDMI effective afin d’éviter un assombrissement prématuré.
2. À **300 secondes**, KDE coupe le signal HDMI. Le service vérifie l’état
   DPMS et maintient la consigne à 0 %. Si KDE a déjà coupé la sortie,
   le service rattrape la mise en veille. Une veille annulée entraîne
   le retour à 80 % au bout de six secondes au plus en fonctionnement normal.
3. Le premier toucher réveille KWin. Dès que la sortie HDMI revient à On,
   le service demande **80 %**. Cette valeur est fixe, la luminosité précédente
   n’est pas lisible par ce protocole.

La commande à 0 % ne prouve pas une consommation nulle. Le contrôleur utilise
le [protocole HID publié par Waveshare](https://files.waveshare.com/wiki/common/HID_brightness.py)
pour un autre modèle, testé ici sur le 5 pouces. Il vérifie le nom, les identifiants USB
et le descripteur HID. Le pilote tactile reste attaché. Seul le compte indiqué
dans le profil peut utiliser le socket. Le contrôleur redemande 80 % s’il ne reçoit
plus de renouvellement pendant 70 secondes et que le matériel reste accessible.

## Réinstallation sur CachyOS ou Arch

### 1. Retrouver la machine

Restaurer le dossier privé depuis sa sauvegarde. Vérifier `hostname`, `id -un`
et le profil affiché par `dotctl status`. Pour retrouver le chemin privé,
consulter `~/.config/dotfiles/private-path`. Si le profil manque, recréer ces
entrées dans `hosts/<nom-hôte>.toml` du dossier privé, en fusionnant les clés
avec les listes et la section existantes.

```toml
modules = ["round-screen", "waveshare-standby/controller"]
[vars]
ROUND_SCALE = "1.5"
STANDBY_HOST = "nom-hote"
STANDBY_USER = "compte-local"
```

Remplacer les deux exemples par les sorties exactes de `hostname` et `id -un`.
Sur une installation neuve, installer [Dotfiles](../../README.md#démarrage).
Exécuter les commandes suivantes dans la session Plasma du compte concerné.

### 2. Restaurer le tactile

```bash
dotctl info round-screen --json
dotctl plan round-screen --json
dotctl apply round-screen
sudo pacman -S --needed cmake extra-cmake-modules gcc qt6-tools
bash ~/.local/share/linux-rond/source/scripts/install-touch-wakeup.sh
qdbus6 org.kde.KWin /Plugins org.kde.KWin.Plugins.LoadedPlugins | grep -Fx linux_rond_touch_wakeup
```

Le module de base installe la zone sûre et les panneaux. Le script tactile
est séparé. Il compile le greffon pour le KWin installé et crée son démarrage
automatique. La révision testée est `cb66cd7d5d48cb359245db327c84fb8ff1b6334c`.
Après une mise à jour de KWin, comparer les deux versions ci-dessous et
relancer le script si elles diffèrent. Ne jamais modifier juste le numéro.

```bash
kwin_wayland --version
cat ~/.local/share/linux-rond/touch-wakeup/kwin-version
```

### 3. Installer la veille complète

```bash
dotctl info waveshare-standby/controller --json
dotctl plan waveshare-standby/controller --json
dotctl apply waveshare-standby/controller
dotctl status waveshare-standby/controller
```

Cette sélection installe aussi le service utilisateur. La partie système
nécessite les droits administrateur à l’installation. Le contrôleur est ensuite
activé automatiquement à la demande. Fermer puis rouvrir la session pour relire
les réglages KDE. Dans `~/.config/powerdevilrc`, vérifier les deux clés de
`[AC][Display]` ci-dessous.

```ini
TurnOffDisplayWhenIdle=true
TurnOffDisplayIdleTimeoutSec=300
```

Le module ne change ni la suspension du PC, ni le verrouillage, ni le branchement.
Le délai anticipé dans le programme est réglé pour cinq minutes. En cas de
changement de délai, adapter aussi `addIdleTimeout` dans le code puis réappliquer.

## Contrôle après redémarrage

```bash
systemctl --user is-active waveshare-idle.service
systemctl is-active waveshare-standby.socket
~/.local/libexec/waveshare-idle --probe && echo "USB accessible"
journalctl --user -b -u waveshare-idle.service -o short-iso
journalctl -b -u waveshare-standby.service -o short-iso
```

Le service et le socket doivent être actifs. Le contrôleur démarre à la première
connexion. Le mode temporaire de diagnostic utilise `/run/waveshare-test/control`
et expire après cinq heures. Un test réussi sur ce chemin ne valide pas
l’installation permanente. Vérifier la présence de `/run/waveshare-standby/control`
et refaire le test après un redémarrage.

Toucher l’écran une fois, fermer la session distante et attendre cinq minutes
sans activité. Observer deux minutes dans le noir, puis toucher une fois.
Attendre une image lisible et vérifier dans le journal la succession
`USB 0%` puis `USB 80%`. Le journal confirme les commandes, l’observation
confirme l’absence de flashs. Refaire le test sur plusieurs heures.

## Dépannage

| Symptôme | Vérification |
| --- | --- |
| Le tactile ne réveille plus l’écran | Vérifier le chargement du greffon et sa version KWin. Une erreur ECM indique que le paquet extra-cmake-modules manque. |
| Le HDMI ne passe pas en veille | Examiner les applications qui bloquent la veille dans Plasma et fermer la connexion distante pendant l’essai. |
| Le HDMI est coupé mais les flashs reviennent | Vérifier le socket permanent, la sonde USB et les journaux. Le seul module utilisateur continue à laisser KDE couper le HDMI quand le contrôleur manque. |
| L’image reste sombre | Réveiller la sortie avec `kscreen-doctor --dpms on`, puis contrôler le service. Le réglage USB ne peut pas être confirmé par une mesure de lumière depuis le PC. |
| La sonde échoue après remplacement de l’écran | Vérifier le modèle et le descripteur avant d’adapter le code. Éviter les permissions globales sur les périphériques tactiles. |

## Retour à la veille KDE seule

Écran allumé et luminosité revenue à 80 %, exécuter les commandes ci-dessous.
La seconde ne concerne que les installations avec la partie système.

```bash
systemctl --user disable --now waveshare-idle.service
sudo systemctl disable --now waveshare-standby.socket
```

La veille KDE reste réglée sur cinq minutes. Retirer le module du profil
privé si la configuration ne doit plus être restaurée. Le réveil tactile
reste installé indépendamment.
