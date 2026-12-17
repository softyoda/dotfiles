# Désactiver KWallet sous Plasma

Sur un poste avec ouverture de session automatique, le portefeuille peut rester
verrouillé. Un logiciel qui réclame plusieurs fois un secret peut alors provoquer
des demandes répétées. Vérifier les messages de KDE avec la commande suivante.

```bash
journalctl --user -b _COMM=ksecretd --grep="Failed to open wallet"
```

## Restaurer ce choix après réinstallation

Ajouter `kwallet-off` aux modules du seul profil privé concerné. Dans la session
Plasma du compte visé, fermer les fenêtres de gestion de portefeuille puis lancer

```bash
dotctl info kwallet-off --json
dotctl plan kwallet-off --json
dotctl apply kwallet-off
dotctl status kwallet-off
```

Le module écrit `Enabled=false` dans les groupes `[Wallet]` et `[KSecretD]` de
`~/.config/kwalletrc`. Il arrête les processus KDE correspondants du compte.
Les fichiers des portefeuilles sont conservés. Une reconnexion peut être utile
aux applications déjà ouvertes. Le profil de connexion automatique reste inchangé.

## Conséquences

Les logiciels qui utilisaient ce portefeuille peuvent redemander une connexion.
Certains proposent un stockage local en clair. Vérifier le mode de stockage
avant de l’accepter. Ce module ne configure aucun autre gestionnaire de secrets.
Ne jamais copier les jetons, les fichiers de connexion de GitHub CLI ou le
contenu du portefeuille dans les dotfiles. Tester la connexion via
`gh auth status --active --hostname github.com` sans afficher de jeton.

## Réactiver

Retirer `kwallet-off` du profil privé pour éviter sa réapplication. Réactiver
les deux composants puis fermer et rouvrir la session.

```bash
kwriteconfig6 --file kwalletrc --group Wallet --key Enabled --type bool true
kwriteconfig6 --file kwalletrc --group KSecretD --key Enabled --type bool true
```
