# Personnel sur Server après activation

## Diagnostic local en lecture seule

Sur Server, depuis une copie vérifiée de la révision déployée, avec Python 3 disponible pour root, lancer une seule commande après le démarrage des services, hors fenêtre de sauvegarde.

```sh
sudo python3 -IB tests/letta/acceptance.py
```

Si Python ne figure pas dans le profil système, utiliser l’interpréteur du nixpkgs verrouillé déjà en cache sur Server.

```sh
python=$(nix build --offline --inputs-from . --no-link --print-out-paths nixpkgs#python3) && sudo "$python/bin/python3" -IB tests/letta/acceptance.py
```

Partager uniquement la ligne JSON émise par le script. Elle contient des noms fixes et des booléens. Le code de sortie vaut 0 si tous les contrôles passent, 1 si un contrôle échoue ou reste invérifiable, 2 si le diagnostic est impossible. En cas d’échec, examiner localement le contrôle concerné avant toute nouvelle activation.

| Contrôles | Résultat attendu sur la configuration native Letta |
| --- | --- |
| Unités systemd | Services actifs, socket de développement et minuterie de sauvegarde actifs |
| `native_unit_pin` | L’unité générée déclare le mode natif, Letta et la révision du connecteur de ce `flake.lock` |
| `webui_loopback`, `searx_loopback`, `letta_port` | Écoutes WebUI et SearXNG limitées à 127.0.0.1 et seule publication Podman de Letta sur 127.0.0.1:4500 |
| `traefik_guard_present` | Règle de rejet des connexions locales à WebUI hors UID Traefik présente dans OUTPUT |
| `persistence_mounted`, `webui_persistent` | Montage de /persist et identité du répertoire WebUI avec sa copie persistante |
| Contrôles `*_private` | Propriétaires, groupes, types et modes des répertoires et du socket conformes |

Le script ne lit ni le contenu des clés, ni les conversations, ni l’environnement des processus. Il ne se connecte à aucun service HTTP ou fournisseur. Il ne change aucune règle et ne lance ni sauvegarde ni redémarrage.

## Vérifications sur l’installation réelle

- Vérifier localement la date et le succès de sauvegardes cohérentes de WebUI, des clés et du répertoire Letta avant toute opération sur les données. Le minuteur seul ne garantit pas la présence de sauvegardes.
- Vérifier l’ordre effectif des règles OUTPUT et l’absence d’acceptation anticipée vers 127.0.0.1:8790. Utiliser uniquement l’adresse HTTPS habituelle pour se connecter. Dans une session privée sans authentification, vérifier le passage par Authelia, puis la double authentification du propriétaire et la conservation de son compte WebUI.
- Vérifier que Personnel est actif dans les Fonctions et que les tâches automatiques de modèle restent désactivées. Ouvrir un nouveau chat enregistré avec Personnel seul. Envoyer `!aide` puis `!etat`, vérifier les commandes et le moteur Letta. Ces commandes locales créent un historique. Ne pas partager les réponses. À la prochaine relance planifiée, vérifier la réouverture de ce chat et la conservation des conversations antérieures.
- Pour les paramètres du conteneur actuel, `sudo podman exec letta personnel-check` vérifie localement l’index MemFS et la configuration OAuth sans inférence. Conserver sa sortie sur place. La validité du compte et les capacités du fournisseur réel restent à constater lors d’une utilisation normale autorisée, sans lancer de requête payante pour le diagnostic.
