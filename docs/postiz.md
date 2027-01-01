# Postiz sur Server

## Exploitation

Le module `modules/server/postiz/default.nix` suit le modèle de Honcho. Le pod Quadlet `postiz-stack` publie seulement `127.0.0.1:4007`. Les archives OCI de `modules/server/images.nix` épinglent Postiz v2.31.0, Temporal auto-setup 1.28.1 et réutilisent PostgreSQL 15 Alpine et Redis 8.2 du dépôt. Le [Compose de la version](https://github.com/gitroomhq/postiz-app/blob/v2.31.0/docker-compose.yaml) illustre PG 17 et Redis 7.2 pour Postiz. Les versions épinglées ont démarré ensemble en test local avec des données jetables. Temporal utilise la visibilité SQL et le namespace default. Aucun Elasticsearch, Spotlight, outil d'administration ou UI Temporal exposé. L'application attend les contrôles de santé. Postiz démarre son orchestrateur et lance son propre `prisma-db-push` via pnpm. Le conteneur peut encore télécharger Prisma 6.5.0 au démarrage. Aucun reset ni option d'acceptation de perte de données ajouté.

Le répertoire persistant `/etc/containersConfig/postiz` contient db, redis, uploads et config. Le rôle postiz possède sa base, le rôle temporal initialise le cluster et les bases temporal et temporal_visibility. Le coordinateur Restic arrête la pile pour une copie physique cohérente, puis la relance. Prévoir cette interruption pour les publications. Borg copie le dépôt Restic. Restaurer hors ligne avec les mêmes images, la même version majeure PG et les mêmes secrets, sur une cible vierge. Tester la restauration hors production. Pour mettre à jour, revoir les migrations et le tag, utiliser le mécanisme existant `scripts/update-container-images.py`, contrôler les autres changements de pins et tester sur copie.

### Préparer et vérifier

1. Vérifier le DNS de `postiz.qgroget.com` vers Traefik et le certificat ACME. Pas de nouveau port pare-feu. Les requêtes GET et HEAD sous `/uploads/` sont accessibles à quiconque connaît le lien, y compris pour un brouillon. Ne pas y déposer de fichiers confidentiels. Traefik transmet directement les requêtes à Postiz, y compris celles de l’API, de MCP et des webhooks. Postiz gère seul l’authentification.
2. Le fichier `secrets/postiz.yaml` est chiffré avec le destinataire age de `.sops.yaml`. Les champs jwt, database et temporal ont été générés aléatoirement. Conserver ces valeurs. Changer les mots de passe après initialisation exige une rotation coordonnée des rôles SQL. `providers` contient du texte env et `analytics` une chaîne JSON initialement vide (`{}`). Aucun compte requis pour démarrer. Les secrets passent par les fichiers SOPS sous /run et LoadCredential. Administrateurs Podman et sauvegardes peuvent accéder à des jetons, limiter leurs droits.
3. Depuis la racine propre du dépôt, inclure les nouveaux fichiers dans la source de flake. En développement, `path:` inclut les fichiers non suivis, donc utiliser exclusivement une copie sans clé ni fichier en clair. Avec Comin, une mise à jour de main peut activer la production. Ne publier qu'après autorisation.

```sh
nix flake check --no-write-lock-file "path:$PWD"
nix eval --raw "path:$PWD#nixosConfigurations.Server.config.system.build.toplevel.drvPath"
nix build --no-link "path:$PWD#nixosConfigurations.Server.config.system.build.toplevel"
# Uniquement sur Server après validation, avec tous les fichiers suivis
sudo nixos-rebuild switch --flake ~/nixos#Server
sudo systemctl status postiz{,-db,-redis,-temporal}.service
sudo podman pod inspect postiz-stack --format '{{.State}}'
sudo journalctl -u postiz -u postiz-temporal --since today
```

Sur une installation neuve, restreindre temporairement l’accès à l’administrateur avant le premier démarrage. Créer la première organisation avec le compte local, se déconnecter et vérifier le refus d’une deuxième inscription avant d’ouvrir l’accès public. [canRegister](https://github.com/gitroomhq/postiz-app/blob/v2.31.0/apps/backend/src/services/auth/auth.service.ts) autorise cette première création avec DISABLE_REGISTRATION=true. Le fournisseur générique fait exception et reste désactivé. Tester un média non sensible sans cookie, puis une publication privée et une tâche différée avant toute publication réelle.

### Si postiz-db redémarre en boucle

Si le journal indique `mkdir: can't create directory '/var/lib/postgresql/data/pgdata': Permission denied`, vérifier les droits après activation. Le répertoire hôte `/etc/containersConfig/postiz` reste privé (`0700`). Son sous-répertoire `db`, monté dans le conteneur, doit être traversable (`0711`) pour que le processus `postgres` accède à `pgdata` (`0700`). La règle tmpfiles corrige aussi un montage existant. Ne pas supprimer `pgdata` ni modifier récursivement ses droits.

Après activation, si PostgreSQL est reparti mais que les services dépendants sont restés inactifs, `sudo systemctl start postiz.service` redemande le démarrage de toute la chaîne. Vérifier les quatre unités puis, une fois Prisma et le backend prêts, `curl -fsS -o /dev/null -w '%{http_code}\n' http://127.0.0.1:4007/auth` doit renvoyer 200. Vérifier que https://postiz.qgroget.com/auth présente la connexion Postiz sans redirection vers Authelia et que /api/public/v1/integrations refuse les requêtes sans clé.

Si le backend signale `cannot have more than 3 search attribute of type Text`, vérifier le namespace avec `sudo podman exec postiz-temporal temporal operator search-attribute list --namespace default`. Postiz a besoin de `organizationId` et `postId`. La configuration empêche Temporal de créer les exemples `CustomStringField` et `CustomTextField`, mais ne supprime pas ceux d’un namespace déjà initialisé. Dans ce cas, vérifier leur utilisation avant toute intervention.

## Fournisseurs

Pour YouTube, utiliser le client **Application Web** du projet Google Cloud `qgroget-postiz`. Télécharger son JSON depuis [Google Auth Platform](https://console.cloud.google.com/auth/clients?project=qgroget-postiz) hors du dépôt. Pour importer ou remplacer les deux identifiants, lancer depuis la racine du dépôt en adaptant le chemin.

```sh
nix shell nixpkgs#sops nixpkgs#python3 --command python3 scripts/postiz-youtube-client.py /chemin/prive/client.json
```

Le script vérifie le projet et l’URI de redirection, puis chiffre uniquement les deux champs dans `secrets/postiz-youtube.yaml` avec la clé publique du dépôt. Versionner ce fichier chiffré. Le JSON téléchargé doit rester hors de Git et du magasin Nix. Le collecteur de statistiques indépendant utilise son propre client Desktop.

Pour les autres fournisseurs, éditer `sops secrets/postiz.yaml` sur une machine de confiance. Remplacer la valeur de providers par un bloc YAML `providers: |-` suivi de lignes indentées `NOM=valeur`, sans export, guillemets ni ligne vide dans une valeur. Indiquer seulement les paires complètes. Ne pas écraser les variables internes ou celles de YouTube.

Après déploiement, répéter « Connect a channel » pour chaque identité, avec sélection du bon compte, de la chaîne ou de la Page. Changer de session fournisseur si nécessaire. Les identifiants sont par application, les consentements par compte. Les quotas d'application sont souvent partagés.

| Fournisseur | Variables SOPS dans providers | URI de redirection exacte |
|---|---|---|
| [YouTube](https://docs.postiz.com/self-host/providers/youtube) | YOUTUBE_CLIENT_ID, YOUTUBE_CLIENT_SECRET | https://postiz.qgroget.com/integrations/social/youtube |
| [Instagram via Facebook](https://docs.postiz.com/self-host/providers/instagram) | FACEBOOK_APP_ID, FACEBOOK_APP_SECRET | https://postiz.qgroget.com/integrations/social/instagram |
| [TikTok](https://docs.postiz.com/self-host/providers/tiktok) | TIKTOK_CLIENT_ID (client key), TIKTOK_CLIENT_SECRET | https://postiz.qgroget.com/integrations/social/tiktok |
| [Facebook](https://docs.postiz.com/self-host/providers/facebook) | FACEBOOK_APP_ID, FACEBOOK_APP_SECRET | https://postiz.qgroget.com/integrations/social/facebook |
| [Threads](https://docs.postiz.com/self-host/providers/threads) | THREADS_APP_ID, THREADS_APP_SECRET | https://postiz.qgroget.com/integrations/social/threads |
| [X](https://docs.postiz.com/self-host/providers/x-twitter) | X_CLIENT_ID, X_CLIENT_SECRET, X_OAUTH_VERSION=2 déjà déclaré dans Nix | https://postiz.qgroget.com/integrations/social/x |

### API et autorisations demandées dans le [code des fournisseurs v2.31.0](https://github.com/gitroomhq/postiz-app/tree/v2.31.0/libraries/nestjs-libraries/src/integrations/social)

- **YouTube**. Client Web Google, origine https://postiz.qgroget.com, écran de consentement et utilisateurs de test. Activer YouTube Data API v3, YouTube Analytics API et YouTube Reporting API. Préfixer chaque scope par `https://www.googleapis.com/auth/`. Liste Postiz complète `userinfo.profile userinfo.email youtube youtube.force-ssl youtube.readonly youtube.upload youtubepartner yt-analytics.readonly`. Vérification OAuth selon audience et scopes. Les projets non audités peuvent être limités aux uploads privés. Le mode test externe peut expirer après sept jours. Quotas par projet, extension soumise à examen.
- **Facebook**. Application Meta, Facebook Login for Business, Graph API Pages et Insights. Ajouter les deux URI Meta. Utiliser une Page administrable, pas un profil personnel. `pages_show_list business_management pages_manage_posts pages_manage_engagement pages_read_engagement read_insights`. Automatisations facultatives `pages_manage_metadata pages_messaging`.
- **Instagram**. Instagram Graph API, compte professionnel associé à une Page accessible. `instagram_basic pages_show_list pages_read_engagement business_management instagram_content_publish instagram_manage_comments instagram_manage_insights`. Automatisations facultatives `pages_manage_metadata instagram_manage_messages`. Le parcours choisi ici est celui de Facebook Login.
- **Threads**. Ajouter le cas d'usage Threads API et accepter l'invitation testeur. `threads_basic threads_content_publish threads_manage_replies threads_manage_insights`. Prévoir les obligations de suppression et désinstallation, le callback OAuth ne les traite pas.
- **Meta**. Pour ces trois parcours, vérifier rôles de test, politiques de confidentialité et suppression, vérification entreprise et App Review pour accès avancé ou comptes externes. Limites de publication et de lecture par produit, aucun abonnement API ajouté ici.
- **TikTok**. Activer Login Kit, Display API et Content Posting API avec Direct Post et Upload. `video.list user.info.basic video.publish video.upload user.info.profile user.info.stats`. Vérifier le domaine de récupération des fichiers si nécessaire. Sandbox et comptes tests avant revue. Les clients non audités sont restreints au privé, une application interne peut être refusée. Plafonds de publication et de lecture, pas de forfait ajouté.
- **X**. Application web confidentielle OAuth 2.0, autorisation lecture et écriture, API v2 et médias. `tweet.read tweet.write users.read media.write like.read offline.access`. Aucun secret OAuth 1.0a requis. Vérifier les crédits et tarifs du portail avant connexion, certaines lectures et écritures sont payantes. Laisser X absent pour éviter ce coût ou couper les statistiques avec DISABLE_X_ANALYTICS=true.

### Mesures demandées par Postiz

Les API peuvent omettre des champs. Le code des méthodes analytics et postAnalytics indique les mesures visées, sans garantie de retour pour un compte particulier.

| Plateforme | Compte | Publication |
|---|---|---|
| YouTube | Minutes vues, durée et pourcentage moyens, abonnés gagnés/perdus, likes. Vues requêtées mais absentes des six séries renvoyées | Instantané vues, likes, commentaires, favoris (champ historique généralement nul ou zéro) |
| Instagram | Followers, portée, vues, likes, commentaires, partages, sauvegardes, réponses, comptes engagés, republications, interactions | Portée, vues et interactions selon format, temps moyen et total et taux de saut des Reels, navigation Stories, activité profil selon disponibilité |
| Facebook | Vues médias, portée unique, interactions, abonnements quotidiens | Portée unique, réactions, clics et ventilation, vues vidéo, lectures Reels et actions selon format |
| TikTok | Abonnés, abonnements, likes cumulés, vidéos, vues et interactions récentes | Vues, likes, commentaires et partages |
| Threads | Vues, likes, réponses, republications, citations | Mêmes compteurs |
| X | Sommes sur les posts récupérés | Impressions, likes, reposts, réponses, citations, signets |

## Collecte indépendante YouTube

Aucune extraction des jetons de Postiz. Les méthodes natives résolvent et renouvellent les jetons en interne et fournissent des agrégats. Aucun contrat stable de délégation des jetons pour les rapports avancés n'a été identifié. Le consentement indépendant évite de donner au collecteur les permissions de publication.

Sur le poste de confiance possédant la clé age, créer un **client Google Desktop** distinct avec Data API v3 et Analytics API, et Reporting API pour Reach. Télécharger le JSON hors dépôt avec des permissions privées. Le flux local PKCE utilise `http://127.0.0.1:<port dynamique>/` sur ce poste, pas le callback Web de Postiz. Les scopes sont youtube.readonly et yt-analytics.readonly, plus yt-analytics-monetary.readonly uniquement avec --monetary.

```sh
# Depuis la racine du dépôt, sur le poste avec navigateur et sops
nix shell --impure --expr 'let pkgs = (builtins.getFlake (toString ./.)).inputs.nixpkgs.legacyPackages.x86_64-linux; in [ pkgs.sops (pkgs.python3.withPackages (p: [p.google-auth-oauthlib p.requests])) ]'
python3 scripts/postiz-youtube.py --client "$HOME/.config/google/client.json"
# Autre chaîne ou ajout des rapports optionnels
python3 scripts/postiz-youtube.py --client "$HOME/.config/google/client.json" --reach --monetary
```

Le script vérifie la chaîne active, écrit le refresh token et les identifiants uniquement sous chiffrement SOPS et conserve les autres entrées. --reach réutilise un job channel_reach_basic_a1 ou le crée sur Google. En cas de refus, autoriser d'abord sans cette option. Dans `analytics`, chaque clé est un ID de chaîne, chaque valeur contient client_id, client_secret, refresh_token et éventuellement monetary, reach_job, since (AAAA-MM-JJ) et budget (nombre de requêtes par passage pour cette chaîne). Ne pas mettre de données réelles dans les exemples ou les journaux. Réappliquer après modification. Un échec pendant le flux peut nécessiter un nouveau consentement.

```sh
sudo systemctl start socialstats.service
sudo systemctl list-timers socialstats.timer
sudo journalctl -u socialstats.service --since today
sudo -u socialreader social-report accounts --limit 10
sudo -u socialreader social-report videos --account "$CHANNEL" --start 2026-01-01
sudo -u socialreader social-report trend --account "$CHANNEL"
sudo -u socialreader social-report milestones --account "$CHANNEL" --video "$VIDEO"
sudo -u socialreader social-report detail --account "$CHANNEL" --video "$VIDEO" --kind traffic
umask 077
sudo -u socialreader social-report retention --account "$CHANNEL" --video "$VIDEO" --html > retention.html
```

Aucun Grafana identifié. Chaque commande fournit du JSON borné à 100 lignes par défaut (500 maximum) ou une table HTML locale avec --html. Courbes sur trend et retention. Filtrer avec --start et --end inclusives. Les agrégats accounts utilisent les totaux de chaîne, videos uniquement les publications. trend sans vidéo porte sur la chaîne. Les jalons représentent les 1, 7 et 30 premiers jours calendaires Pacifique, jour de sortie inclus. Ils ne mesurent pas exactement 24, 168 ou 720 heures. Comparer reported_days avec horizon, les données manquantes ne valent pas zéro. Un retard de publication des rapports est normal.

Pour un agent autorisé, lancer la seule commande social-report sous l'identité socialreader via un exécuteur local contrôlé. Aucun droit sudo supplémentaire accordé. PostgreSQL 17 utilise un socket Unix, port logique 55432 et authentification peer. Le rôle lecteur voit toutes les chaînes et les revenus s'ils sont activés. Les requêtes de recherche sont du contenu externe non fiable. Limiter l'export à des agrégats nécessaires, supprimer les exports à la révocation, ne pas transmettre de données personnelles à un modèle externe sans consentement.

### Couverture du collecteur

| Source et type pour --kind | Disponibilité |
|---|---|
| Data API, snapshot | Inventaire par playlist des uploads, date de publication, compteurs courants de chaîne et vidéo. Abonnés éventuellement masqués ou arrondis. Aucun instantané antérieur reconstitué |
| Analytics, daily | Par chaîne et vidéo, views, engagedViews, likes, comments, shares, estimatedMinutesWatched, averageViewDuration en secondes, averageViewPercentage, subscribersGained et subscribersLost. Attribution vidéo limitée aux actions rattachées à celle-ci |
| Analytics, type | creatorContentType dont SHORTS, vues, vues engagées et minutes. Les vues Shorts et vues engagées ont des définitions différentes depuis le 31 mars 2025. Pas de classification par durée ni de taux « vu ou balayé » déduit |
| Analytics, retention | Une vidéo par requête. elapsedVideoTimeRatio, audienceWatchRatio (peut dépasser 1 si relecture), relativeRetentionPerformance. Pas de chronologie individuelle des spectateurs |
| Analytics, traffic et search | Sources dont flux Shorts, top 25 des termes YouTube Search par vues si les seuils de confidentialité le permettent |
| Analytics, country, audience, device | Pays et appareils par vues et minutes, pourcentage par âge et genre. Dimensions séparées, résultats partiels possibles |
| Analytics, revenue | Par jour, estimations en USD, revenus publicitaires, impressions publicitaires, lectures monétisées, CPM et CPM par lecture. Dépend du programme partenaire, des droits et du consentement monétaire |
| Reporting, reach | video_thumbnail_impressions et video_thumbnail_impressions_ctr par vidéo et jour, selon éligibilité et disponibilité du job. Ces impressions de miniatures ne représentent ni les impressions publicitaires ni toutes les apparitions dans le flux Shorts |

Le timer tourne chaque jour à 06 h 15, avec décalage aléatoire de dix minutes. L'inventaire est rafraîchi à chaque passage. La série daily relit 30 jours et remonte par tranches de 90 jours, par défaut sur 90 jours au total. Régler since pour remonter plus loin. Les autres ventilations Analytics portent sur les 30 derniers jours ou depuis publication si plus récente. Les rapports Reach sont limités aux fichiers encore fournis par Google, généralement 30 jours pour les fichiers historiques et 60 pour les rapports courants. Ne pas additionner des fenêtres glissantes. Les clés uniques et les mises à jour SQL empêchent les doublons.

Le budget initial de 500 appels par chaîne inclut pagination, renouvellements et tentatives. Ce compteur local ne remplace pas les quotas Google par API et par projet. Ajuster selon la taille de l'inventaire et le nombre de chaînes. La chaîne passe en premier, puis les vidéos les moins récemment traitées. Un inventaire plus grand que le budget doit être traité avec un budget supérieur. Cinq tentatives maximum, attente exponentielle sur erreurs réseau, 429 et 5xx, arrêt sur quota. Les refus de rapports optionnels sont journalisés sans jetons et signalent une collecte partielle. L'orchestrateur Postiz reste indépendant.

### Conservation et retrait du consentement

Les statistiques autorisées sont conservées dans /var/lib/postgresql/socialstats-17 sous la persistance existante. Pas de copie historique Restic de cette base afin de permettre l'effacement. Perte du disque = perte des instantanés et fenêtres non reconstituables. Les données applicatives de Postiz et leurs sauvegardes ont leur propre cycle, à traiter également en cas de demande d'effacement.

Contrôler quotidiennement les échecs du timer. La suppression d'une chaîne de la configuration, invalid_grant, une identité différente ou la disparition d'une vidéo d'un inventaire complet entraînent une suppression en cascade. Une autorisation non vérifiée depuis 29 jours expire au prochain passage. En cas d'arrêt prolongé ou de secret illisible, intervenir manuellement avant l'échéance. Pour révoquer, lancer sur le poste de confiance `python3 scripts/postiz-youtube.py --revoke "$CHANNEL"`, réappliquer aussitôt le fichier chiffré et lancer socialstats.service. La révocation Google peut affecter d'autres autorisations du même projet. Supprimer les jobs Reporting inutilisés et les exports locaux. Prévoir information et consentement des titulaires, droit d'effacement et lien vers [les permissions Google](https://security.google.com/settings/security/permissions).

### Références et tests

- [Installation Postiz](https://docs.postiz.com/self-host/installation/docker-compose) et [version v2.31.0](https://github.com/gitroomhq/postiz-app/releases/tag/v2.31.0).
- [Rapports Analytics](https://developers.google.com/youtube/analytics/channel_reports), [métriques](https://developers.google.com/youtube/analytics/metrics), [dimensions](https://developers.google.com/youtube/analytics/dimensions), [Reporting](https://developers.google.com/youtube/reporting/v1/reports/channel_reports), [règles de stockage III.E.4](https://developers.google.com/youtube/terms/developer-policies).
- Tests locaux sur une instance PostgreSQL 17 jetable uniquement, avec Python 3.11+, psycopg 3 et requests. Créer les rôles socialstats et socialreader et la base socialstats détenue par socialstats. Lancer `TEST_DB='dbname=socialstats user=socialstats' python3 -B tests/postiz/test_collect.py`. Les appels Google sont simulés. Le script de test annule ses transactions.

## Périmètre et état des vérifications

Base Git `749b095aa6f68fbfaf31fc6ef8ed9e4c4a21747f`. Le patch s'applique depuis la racine avec `git apply --check /chemin/postiz.patch` puis `git apply /chemin/postiz.patch`. Ne pas le réappliquer dans le clone Cloud déjà modifié.

| Fichiers | Objet |
|---|---|
| `modules/server/default.nix`, `modules/server/images.nix` | Import et versions |
| `modules/server/postiz/default.nix`, `modules/server/postiz/analytics.nix` | Pod, proxy, SOPS, Restic, PostgreSQL, timer et lecteur |
| `modules/server/postiz/collect.py`, `schema.sql`, `report.py` dans le même dossier | Collecteur, migration et interface |
| `.sops.yaml`, `secrets/postiz.yaml` | Règle age existante réutilisée et valeurs chiffrées |
| `scripts/postiz-youtube.py`, `tests/postiz/test_collect.py` | Consentement local et tests |
| `docs/postiz.md`, `.agent/memory/MEMORY.md`, `.agent/memory/daily/2026-12-28.md` | Guide et notes du dépôt |

Vérifications locales sur machine Cloud sans activation de Server.

- Évaluation ciblée Server, génération des cinq unités avec Quadlet 6.2.1 en mode dry-run, routes Traefik, mode socket seul et quatre unités de sauvegarde vérifiés. Les trois modèles d'environnement dans les dérivations Nix contiennent des marqueurs SOPS. Ce contrôle ne couvre pas une fermeture système construite et déployée.
- Chiffrement SOPS vérifié. Test de réécriture du fichier sur clé age jetable et consentement simulé. Le fichier réel n'a pas été déchiffré.
- Six tests sur PostgreSQL 17, initialisation du rôle Postiz, migrations répétées, refus d'écriture du lecteur, requêtes JSON et rendu HTML testés. Analyse statique Python avec Ruff. Syntaxe Nix, Alejandra, Deadnix et Statix sur le nouveau module.
- `nix flake check --no-build` réussi. Le contrôle avec builds a été interrompu par la limite mémoire de l'environnement. Le blocage initial lié à n8n a été traité sur main dans la PR #134.
- Le 2026-12-30, démarrage puis redémarrage local sous Podman avec les quatre archives épinglées et des données jetables. Même identifiant de cluster PostgreSQL et 91 tables après redémarrage. Réponses HTTP 200 sur `/auth` et `/api/auth/can-register`. Restent à valider le build intégral, le parcours TLS/SSO, le premier administrateur, la restauration et les appels réels des fournisseurs.
