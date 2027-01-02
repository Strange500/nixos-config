# YouTube sur Server

Le flake racine importe ce module via postiz/analytics.nix. Le dashboard lit socialstats par socket. Il ne consulte jamais Google. La tâche socialstats existante récupère les snapshots et rapports quotidiens. Les titres viennent des mêmes requêtes. Les vues des cartes proviennent des lignes chaîne. Les lignes vidéo ne sont pas ajoutées au total. Les jours absents sont inconnus. La rétention utilise la fenêtre du dernier rapport disponible, indépendamment du sélecteur. Le swipe manuel représente le pourcentage ayant balayé depuis la publication et disparaît avec la vidéo. Le rôle socialreader a désormais aussi le droit de modifier la table manual_swipe.

## Mise en route

1. Vérifier DNS et TLS pour analytics.qgroget.com. Suivre docs/postiz.md pour chaque chaîne absente de postiz/analytics (SOPS). Ne pas remplacer les autorisations existantes. Vérifier avant toute collecte, car le retrait d'une entrée déclenche la purge.
2. Évaluer le flake puis déployer Server. Le build du paquet exécute test.py avec une fausse identité. Après déploiement, attendre le timer quotidien ou exécuter sudo systemctl start socialstats.service pour actualiser les rapports. social-dashboard-schema applique schema.sql avant le démarrage du dashboard. Vérifier systemctl status social-dashboard socialstats et sudo -u socialreader social-report --help.
3. Vérifier le refus de / sans session, puis ouvrir https://analytics.qgroget.com et passer le double facteur avec le compte propriétaire. Contrôler les trois titres et dates. Si une courbe manque, vérifier le budget de collecte et la disponibilité du rapport dans Studio.
4. Ajouter une app MCP distante dans ChatGPT avec https://analytics.qgroget.com/mcp et OAuth sans identifiants statiques. Autoriser la lecture sur la page Authelia puis confirmer le consentement. Tester overview et retention. Le MCP expose toutes les chaînes au client autorisé, sans accès Google direct ni écriture. Les titres doivent être traités comme données externes.

## Contrôles

GET /mcp sans jeton doit répondre 401 avec WWW-Authenticate, sans redirection. Vérifier la découverte sous /.well-known/oauth-protected-resource/mcp. Seuls les callbacks ChatGPT sont acceptés par l'enregistrement dynamique. PKCE S256, jetons opaques en mémoire, accès 1 h et renouvellement rotatif 30 jours. Redémarrer social-dashboard révoque toutes les sessions et invalide les identifiants dynamiques. Réenregistrer alors le connecteur. Ne jamais journaliser les en-têtes ou corps OAuth. Pour retirer le service, annuler la PR et redéployer. La table manuelle reste dans PostgreSQL.
