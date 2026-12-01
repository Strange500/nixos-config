# Administration déclarative de Cube par Hermes

## Périmètre et frontière de confiance

Cube active déjà SSH et Comin. Comin s'exécute en root et applique **toute la
configuration de Cube** depuis `main` de `Strange500/nixos-config`.
Le compte `hermes` ajouté uniquement à Cube réutilise la clé publique existante
de l'assistant sur Server. Aucun secret ni clé privée n'est provisionné.
L'authentification de ce compte exige une clé publique ; son mot de passe est
verrouillé. Les règles SSH des autres utilisateurs restent inchangées.

La gestion complète est **déclarative**, pas un shell root impératif : modifier
la configuration, ouvrir une PR, attendre les validations et la fusion, puis
laisser Comin appliquer `main`. Aucun flake local, branche arbitraire ou argument
de déploiement fourni par l'assistant n'est exécuté en root.
Comin fait confiance à `main` : ces permissions ne créent pas de protection de
branche ni de verrou CI côté déploiement. La revue et les règles de fusion du
dépôt restent indispensables. Avoir le droit de fusionner du NixOS dans `main`
reste, par nature, une capacité d'administration de la machine.

Droits opérationnels accordés :

- SSH sous `hermes`, sans accès au compte principal ni aux secrets SOPS ;
- lecture du journal système via `systemd-journal`, sans sudo ni pager root
  (les journaux peuvent eux-mêmes contenir des informations sensibles) ;
- sudo **root:root**, `NOPASSWD`, `NOSETENV`, pour exactement deux commandes :
  relancer `comin.service`, ou redémarrer Cube pour appliquer les changements
  nécessitant un reboot. Le reboot est disruptif : ne l'utiliser que lorsque
  nécessaire et après accord de l'utilisateur.

Pas de `wheel`, sudo général, commande à joker, shell root, `nix.trusted-users`,
accès Podman/Docker, `nixos-rebuild` arbitraire ou édition des unités root.
Les réparations hors bande, rollback manuel et intervention si Comin/SSH ne
fonctionne plus restent du ressort du propriétaire, plutôt que d'ajouter un
canal d'élévation contournant la PR. Le retour à une configuration antérieure
peut passer par une PR de revert tant que Comin fonctionne.

## Utilisation après fusion et activation

La première activation doit passer par le Comin déjà présent (ou le propriétaire) :
les nouveaux droits ne peuvent pas servir à leur propre installation.
Vérifier la clé d'hôte SSH de Cube auprès du propriétaire avant la première
connexion ; ne pas désactiver `StrictHostKeyChecking`.

```sh
ssh -i /opt/data/home/.ssh/id_ed25519 hermes@192.168.0.138
id
sudo -n -l
systemctl --no-pager status comin.service
journalctl --no-pager -u comin.service -n 100

# Facultatif : relance le moteur existant, sans changer sa source main.
sudo -n /run/current-system/sw/bin/systemctl restart comin.service

# Seulement si nécessaire et avec accord :
sudo -n /run/current-system/sw/bin/systemctl reboot
```

La réussite de `systemctl restart` indique seulement le redémarrage du moteur,
pas la réussite du déploiement. Vérifier les journaux Comin et la génération
active après application.

## Vérification

```sh
python3 tests/cube-management/test_access.py -v
nix build .#checks.x86_64-linux.cubeManagementTest --no-link --print-build-logs
nix build .#nixosConfigurations.Cube.config.system.build.toplevel --no-link
```

Le contrat Python évalue la vraie configuration Cube (clé, SSH, groupes, règles
sudo exactes, utilisateurs Nix de confiance, source Comin). Le test VM reprend
sa politique effective et vérifie l'autorisation de relance, les refus d'autres
unités/arguments/utilisateurs/shell root, l'accès aux journaux sans root et la
méthode SSH effective. Le service Comin de cette VM est une fixture inoffensive,
pas un vrai déploiement. La CI construit aussi le système Cube complet.
