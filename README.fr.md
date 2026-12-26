<div align="center">

<img src="assets/icon-1024.png" width="112" alt="Logo Ember">

# Ember

**Le coût réel de tes IA de développement, dans la barre des menus de ton Mac.**

Quotas en direct · dépense en équivalent API · projections · 100 % local

[![Dernière version](https://img.shields.io/github/v/release/AlexMouth/Ember?label=version&color=F97316)](https://github.com/AlexMouth/Ember/releases/latest)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-111111?logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-M1%2B-555555)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![100 % local](https://img.shields.io/badge/donn%C3%A9es-100%20%25%20locales-22C55E)

[English](README.md) · **Français**

### [⬇︎ Télécharger Ember](https://github.com/AlexMouth/Ember/releases/latest)

[Pourquoi Ember](#pourquoi-ember) · [Fonctionnalités](#fonctionnalités) · [Agents pris en charge](#agents-pris-en-charge) · [Installation](#installation) · [Confidentialité](#confidentialité) · [Prix des modèles](#prix-des-modèles) · [Développement](#développement)

</div>

---

## Pourquoi Ember

Tes agents de code laissent déjà des journaux détaillés sur ton disque. Ember les lit et répond à trois questions, sans compte, sans serveur et sans configuration :

| | Question | Réponse d'Ember |
| :---: | --- | --- |
| 🔋 | **Combien il me reste ?** | Le quota de ton abonnement (fenêtre de 5 h et hebdomadaire), avec l'heure du prochain reset. |
| 💸 | **Combien ça m'aurait coûté ?** | La dépense en équivalent API, par jour, par modèle et par projet. |
| 📈 | **Est-ce que je tiens le rythme ?** | Ta consommation comparée au rythme idéal, et une projection jusqu'au reset. |

## Fonctionnalités

### Premier lancement

À la première ouverture, un accueil en cinq écrans montre les IA trouvées et ce qu'elles ont dépensé sur 30 jours, puis te laisse choisir ce qu'affiche la barre des menus, les alertes et un budget. Les notifications ne sont demandées que si tu cliques sur « Autoriser ». Pour le revoir : *Réglages › À propos*.

### Barre des menus

Une flamme discrète, **verte** tant que tout va bien, **orange** à partir de 80 % du quota, **rouge** à partir de 95 %. À côté, le chiffre qui t'intéresse : quota restant ou dépense du jour, avec une mini-jauge en option. Le quota affiché est celui de la fenêtre la plus proche de sa limite (« 5 h · 12 % »), qui règle aussi la couleur et la jauge. Si le relevé est ancien, un « ? » suit le pourcentage, et la flamme colorée ou la jauge est estompée.

Un clic ouvre le popover :

- en grand, l'IA la plus proche de sa limite, avec le pourcentage restant et les barres de chaque fenêtre (5 h, hebdomadaire…) ; les autres tiennent sur une ligne chacune. Trois IA au plus sont visibles, « … » ouvre le tableau de bord pour le reste ;
- les sessions en cours, de Claude, Codex, Gemini et Mistral : une carte détaillée (projet, temps actif sans les pauses de 10 min ou plus, coût et modèle), ou une ligne chacune quand plusieurs tournent en même temps ;
- la dépense du jour comparée à une journée habituelle (la médiane de tes jours avec dépense), en orange quand la journée est inhabituelle, celle des 30 derniers jours, et les sources les plus actives ;
- un mini-graphique des 7 derniers jours, aujourd'hui compris, avec une ligne pointillée pour une journée habituelle. Survole un jour pour voir sa dépense.

Choisis ce que montre le popover dans *Réglages › Barre des menus › Contenu du menu*.

<kbd>⌘R</kbd> actualiser · <kbd>⌘D</kbd> tableau de bord · <kbd>⌘,</kbd> réglages · <kbd>⌘Q</kbd> quitter

Un **raccourci clavier global**, désactivé au départ, peut aussi ouvrir ce popover depuis n'importe quelle app. Choisis-le dans *Réglages › Général*.

Ember a aussi une **icône dans le Dock** : un clic ouvre le tableau de bord. Un clic droit donne tes dernières conversations, l'actualisation, la pause des alertes et les réglages. L'icône porte le quota restant, ou la dépense du jour, ou rien. Tout se règle dans *Réglages › Général*, où tu peux aussi la masquer.

### Tableau de bord

- **Vue d'ensemble :** dépense, tokens, rythme et projection du mois, avec une fourchette probable. Les modèles sans prix ou à prix approché sont signalés sous les totaux.
- **Courbes de quota :** consommation réelle face au rythme idéal, zones d'avance et de retard, projection au rythme actuel et infobulle au survol.
- **Sections repliables :** un clic sur le titre replie ou déplie sessions, classements et cartes d'Analyses. Ember retient ton choix.
- **Infobulles :** sur les graphiques de dépense, le détail suit la souris (il reste en haut du graphique si les animations sont réduites dans macOS).
- **Classements :** modèles et projets triés par coût, avec barre proportionnelle et part du total. Les projets du même nom sont distingués par leur dossier parent. Clique sur une ligne pour ne voir que ce modèle ou ce projet dans toutes les pages.
- **Périodes :** aujourd'hui, 7 ou 30 jours, tout, ou deux dates de ton choix. Ember retrouve la page, la période, les filtres et l'ordre des sessions à sa réouverture, mais pas un jour choisi dans le calendrier ni une recherche.
- **Comparaison :** la dépense et les tokens sont comparés avec la même durée juste avant, avec les mêmes filtres (sauf pour « Tout »). Si la période comprend aujourd'hui, la comparaison s'arrête à la même heure le dernier jour. Cette dernière heure est estimée. Si l'historique d'un agent est trop court, Ember ne compare pas et nomme cet agent au survol.
- **Répartition des tokens :** entrée, sortie, lecture et écriture du cache, chaque barre ayant la longueur de sa part du total.
- **Une page par agent,** avec ses propres modèles, projets et tokens.
- **Sessions :** sur les pages de Claude, Codex, Gemini et Mistral, l'historique des sessions de cet agent avec le titre de la conversation (Claude Code, Codex et Mistral Vibe, quand il existe), le projet, la date, le temps actif, les tokens, le coût et le dernier modèle utilisé. Trie-les par date, coût, temps actif ou tokens, et cherche par titre, projet ou modèle. Pour Claude Code, un bouton copie la commande qui rouvre la conversation dans son dossier, tant que son journal et son dossier existent. En mode discret, les titres sont masqués. Les filtres par période et par projet s'y appliquent. Le coût et les tokens portent toujours sur toute la session. Le bouton d'export enregistre en CSV toutes les sessions trouvées, dans l'ordre affiché : identifiant, début, dernier message (heure locale), projet, modèle, messages, tokens, minutes actives et coût. Les titres et le chemin des projets n'y figurent pas. Pour Codex, « messages » compte les requêtes, et une session lue seulement dans sa base locale n'a qu'un total estimé, sans temps actif. Kiro et Cursor n'ont pas de liste de sessions : ils ne gardent qu'un total estimé par conversation.
- **Conversations épinglées :** l'étoile garde une conversation en haut de l'historique.
- **Prix d'une conversation :** le prix de chaque message en courbe, avec les résumés automatiques de Claude Code repérés et ce que coûtait un message juste avant et juste après, plus la part de ses sous-agents.
- **Coût par outil (estimation) :** ce que pèsent les commandes du terminal, la lecture de fichiers, les connecteurs… dans le prix des conversations Claude Code. Les journaux ne donnent pas de prix par outil : Ember le calcule d'après la taille des échanges.
- **Recherche partout :** <kbd>⌘K</kbd> trouve une conversation de n'importe quelle IA, un projet, une page ou un réglage. Les flèches choisissent, <kbd>Entrée</kbd> ouvre, <kbd>Échap</kbd> ferme.
- **Clavier :** <kbd>⌘1</kbd> à <kbd>⌘9</kbd> changent de page, dans l'ordre de la barre latérale.

Le graphique de dépense existe en **quatre styles**, au choix dans *Réglages › Général › Tableau de bord* :

| Style | Ce qu'il montre |
| --- | --- |
| **Barres et moyenne** | Barres empilées par source ou par modèle, avec la moyenne. Par jour, semaine ou mois. |
| **Cumul du mois** | Courbe cumulée, projection de fin de mois avec sa fourchette et comparaison avec le mois dernier. |
| **Calendrier** | Un carré par jour, coloré selon la dépense, avec le détail au survol. Clique sur un jour pour n'afficher que lui, et à nouveau dessus pour revenir. Au clavier : Tab, flèches et Entrée. Chaque jour a aussi une description pour VoiceOver. |
| **Période en cours** | Barres fines, période en cours mise en avant, sans les jours vides. |

### Quota Claude en direct

Ember affiche le **vrai pourcentage** de ton abonnement Claude. Il le demande à **Claude Code**, qu'il lance brièvement en arrière-plan, sans outils ni serveurs MCP et sans envoyer de message à Claude. Claude Code utilise sa propre connexion : **Ember n'accède ni au jeton ni au trousseau.**

Il faut avoir installé [Claude Code](https://code.claude.com/docs/fr/setup) (la version du Terminal) et s'y être connecté avec un abonnement Claude. Les relevés sont espacés d'au moins 4 minutes, et davantage après plusieurs échecs.

Si ton abonnement a aussi des limites hebdomadaires par modèle (Opus, Sonnet…), chacune a sa carte « Hebdomadaire · Opus » et son alerte.

Si la lecture échoue, Ember le signale, réessaie tout seul, estime la session de 5 h à partir de ta consommation et affiche la date des relevés anciens. Si la connexion de Claude Code a pris fin, reconnecte-toi avec `/login`.

Cette lecture utilise une fonction **expérimentale** de Claude Code (`get_usage`) : une mise à jour de Claude Code peut l'interrompre.

### Alertes

- **Budget mensuel :** notification à 80 % puis à 100 %. À partir du 5 du mois, une autre te prévient si la projection dépasse le budget.
- **Budget par projet :** un montant mensuel pour chaque projet de ton choix, avec les mêmes alertes à 80 % et à 100 %. La dépense de chacun s'affiche dans la vue d'ensemble.
- **Quota :** notification au seuil de ton choix (un seul : 30, 20, 10 ou 5 % restants), quand la limite est atteinte, puis quand le quota est de nouveau disponible. Une autre, désactivée au départ, te prévient s'il risque de s'épuiser avant sa réinitialisation. Chacune se désactive séparément.
- **Journée inhabituelle :** quand une journée coûte au moins 3 fois une journée habituelle (la médiane de tes jours avec dépense) et plus de 10 $, souvent une IA qui tourne en boucle. Une fois par jour au plus, après 7 jours d'usage, et tu peux la désactiver.
- **Bilan de la semaine :** à partir du lundi à 8 h, ta dépense de la semaine passée, son évolution et le projet principal. Si ton Mac était éteint, il arrive plus tard dans la semaine. Il n'y en a pas après une semaine sans dépense, et tu peux le désactiver.
- **Un clic** sur une notification ouvre la page concernée. Des boutons mettent les alertes en pause une heure ou, quand il s'agit d'une conversation, l'ouvrent.

### Réglages

- Une fenêtre dans l'esprit de Réglages Système, avec un aperçu en direct de l'icône de la barre des menus.
- **Données et prix :** pour chaque modèle utilisé, le prix appliqué, le coût total et l'origine du prix.
- **Euros :** affiche les montants en euros, au taux que tu écris toi-même : Ember n'interroge aucun site. Les prix des modèles et les exports CSV restent en dollars.
- **Export CSV :** choisis la période, l'agent, le modèle, le projet et l'emplacement du fichier. Depuis le tableau de bord, l'export reprend les filtres affichés. Le fichier contient le nom des projets, jamais leur chemin. Pour Codex, la colonne `messages` compte les relevés d'usage.
- **Masquage :** dans *Sources*, masque les agents et les projets qui ne t'intéressent pas. Ils disparaissent de l'affichage, des totaux, des alertes et de l'export. Leurs données sont toujours lues et conservées : tu peux les réafficher à tout moment.
- **Dossier de données** accessible en un clic.
- **Zone de danger :** effacement des données d'Ember, protégé par une confirmation par saisie.

### Mises à jour intégrées

Ember se met à jour depuis les Releases GitHub. Chaque archive porte une **signature Ed25519**, vérifiée avant l'installation.

Avant d'installer, tu peux lire les notes de la version proposée dans *Réglages › À propos*. Dans la barre des menus, « Voir les nouveautés » ouvre cette page. Ember affiche ces notes sans charger d'image ni ouvrir leurs liens. Très longues, elles sont coupées. Si tu as sauté des versions, leurs notes sont sur GitHub, avec « Toutes les versions ». La signature protège l'archive, pas les notes.

Ember garde l'ancienne version jusqu'à ce que la nouvelle ait tourné 10 secondes et terminé sa première lecture (en une minute au plus), ou que tu la quittes normalement. Si la nouvelle version ne s'ouvre pas ou s'arrête brutalement avant, l'ancienne est remise et rouverte, avec un avertissement, visible aussi hors ligne. Une version encore ouverte n'est jamais arrêtée de force. Ce retour automatique revient seulement à l'ancienne app, pas aux anciennes données. Il dépend de la version **depuis laquelle** tu mets à jour : il n'existe pas dans la 0.9.1 ni avant.

## Agents pris en charge

| Agent | Dépense et tokens | Quota | Source lue |
| --- | :---: | :---: | --- |
| **Claude Code** | ✓ | ✓ en direct | `~/.claude/projects/**/*.jsonl` |
| **Codex** | ✓ | ✓ | `~/.codex/sessions/**/*.jsonl` et `.jsonl.zst` |
| **Gemini CLI** | ✓ | — | `~/.gemini/tmp/*/chats/**/*.jsonl` et, pour les anciennes versions, `~/.gemini/tmp/*/chats/*.json` |
| **Mistral Vibe** (application et terminal) | ✓ | — | `~/.vibe/logs/session/**/meta.json` et `~/.vibe/logs/session/unified/*/journal/*.jsonl` |
| **Kiro CLI** | ✓ | — | base SQLite locale de Kiro |
| **Cursor** | ✓ si disponible | — | `state.vscdb` |

Codex compresse ses anciennes sessions : pour les lire, Ember a besoin de `zstd` (`brew install zstd`). Sans lui, il estime leur usage à partir du total enregistré par Codex, quand il existe, et le signale dans les Sources.

Ember repère aussi les autres IA installées ou lancées sur le Mac (Copilot, ChatGPT, Kimi…) et les liste dans les Sources, même lorsqu'elles ne laissent aucun compteur lisible.

## Installation

1. Télécharge **`Ember-x.y.z.dmg`** depuis la [dernière release](https://github.com/AlexMouth/Ember/releases/latest).
2. Ouvre le `.dmg` et glisse **Ember** dans **Applications**.
3. Lance Ember : la flamme apparaît dans la barre des menus.

> [!NOTE]
> Ember est signé en ad-hoc mais n'est pas notarisé par Apple. Au premier lancement, fais un clic droit sur Ember, puis **Ouvrir**, et confirme avec **Ouvrir**. Si macOS bloque toujours l'app :
>
> ```bash
> xattr -dr com.apple.quarantine /Applications/Ember.app
> ```

**Configuration requise :** macOS 14 Sonoma ou plus récent, sur un Mac Apple Silicon (M1 ou plus récent). Les Mac Intel ne sont plus pris en charge depuis la 0.16.0. Sur macOS 26, l'interface adopte Liquid Glass. Ember s'affiche en français ou en anglais, selon la langue de ton Mac. Pour la changer pour Ember seul : *Réglages › Général › Langue* dans Ember.

## Confidentialité

> [!IMPORTANT]
> **Tout est calculé sur ton Mac.** Ember n'a ni compte ni serveur, ne collecte rien et n'envoie aucune statistique d'usage.

- **Fichiers :** les journaux des agents sont ouverts en lecture seule. Le cache (qui contient les titres des conversations), l'historique de quota (35 jours), l'historique d'usage et l'historique des prix restent dans `~/Library/Application Support/Ember`. Tout comme `summary.json`, un court résumé (dépense, 7 derniers jours, quotas) que d'autres apps de ton Mac peuvent lire ; Ember ne l'envoie nulle part.
- **Mistral Vibe :** Vibe efface ses anciens journaux mais garde le total de chaque conversation. Ember compte à leur date les requêtes qu'il a pu lire, et place le reste au début de la conversation.
- **Journaux supprimés :** quand un journal de Claude Code, Codex, Gemini CLI ou Mistral Vibe disparaît, l'usage qu'Ember y avait déjà lu est conservé, sans limite de durée et sans être compté deux fois. Seuls les dates, modèles, projets (nom et chemin du dossier), tokens, identifiants et l'utilisation du mode rapide sont enregistrés, jamais le contenu des conversations. Un journal supprimé avant qu'Ember l'ait lu ne peut pas être récupéré. Pour tout effacer, ouvre la *Zone de danger* des réglages.
- **Réseau :** Ember ne contacte que GitHub, pour ses mises à jour et ses règles de prix, et models.dev, une fois par jour, pour télécharger la liste publique des prix. Aucune donnée d'usage n'est envoyée. Le téléchargement des prix se désactive dans *Réglages › Données et prix*.
- **Claude Code :** pour lire le quota, Ember lance Claude Code. Celui-ci communique avec Anthropic et peut mettre à jour ses propres fichiers et sa connexion. Cette lecture se désactive dans *Réglages › Compte Claude*.

## Prix des modèles

Les coûts sont exprimés en **équivalent API** : ce que tu aurais payé à l'usage pour les mêmes tokens. Pour chaque modèle, Ember retient le premier prix trouvé dans cet ordre :

| # | Source | Emplacement |
| :---: | --- | --- |
| 1 | **Tes prix personnalisés** | `~/Library/Application Support/Ember/pricing-overrides.json` |
| 2 | **[models.dev](https://models.dev)**, copie intégrée à l'app puis actualisée chaque jour | `Sources/Ember/Resources/pricing.json`, puis `~/Library/Application Support/Ember/price-history.json` |
| 3 | **Prix intégrés** pour les modèles absents de models.dev | `Sources/Ember/Resources/pricing-fallbacks.json` |
| 4 | **Même famille (≈)** : un nouveau modèle hérite du prix de sa famille (`opus`, `sonnet`, `gpt-5`…) | `Sources/Ember/Resources/pricing-fallbacks.json` |

Un modèle sans prix connu est compté **0 $** et signalé dans le popover, sous les totaux du tableau de bord et en rouge dans *Réglages › Données et prix*.

**Changements de prix :** Ember garde les anciens prix de models.dev, et chaque usage est compté au prix connu de son jour. Un modèle retiré de models.dev garde son dernier prix. Tes prix personnalisés, eux, s'appliquent à tous les jours. Quelques limites :

- un nouveau prix s'applique à partir du jour où Ember l'a vu, qui peut être postérieur à sa date officielle ;
- les prix d'avant le premier relevé ne sont pas connus : le plus ancien prix connu les remplace ;
- une correction faite par models.dev est traitée comme un changement de prix, et un prix payant qui passe à zéro est ignoré.

**Requêtes longues, mode rapide et suppléments :** certaines requêtes coûtent plus cher que le prix habituel. Ember applique ces règles à chaque requête, avant de faire les totaux : plusieurs petites requêtes ne comptent jamais comme une longue.

| Modèle | Quand | Entrée et cache | Sortie |
| --- | --- | :---: | :---: |
| Claude Haiku 5.5 | plus de 100 000 tokens envoyés | × 5 | × 5 |
| Gemini 3.1 Pro Preview (et sa version `customtools`) | plus de 200 000 tokens envoyés | × 2 | × 1,5 |
| Gemini 2.5 Pro, jusqu'au 30 novembre 2026 | plus de 200 000 tokens envoyés | × 2 | × 1,5 |
| GPT-5.4 et GPT-5.4 Pro (Codex) | plus de 272 000 tokens envoyés | × 2 | × 1,5 |
| Claude Fable 5.2, Mythos 5.2, Opus 5.5 et Opus 5 | mode rapide | × 2 | × 2 |
| Codex, tous les modèles | mode rapide (`priority`) | × 2 | × 2 |
| Claude, tous les modèles | traitement aux États-Unis seulement | × 1,1 | × 1,1 |

Claude compte aussi chaque recherche web 0,01 $, en plus des tokens. Les majorations se cumulent : une requête Opus 5.5 rapide traitée aux États-Unis coûte 2 × 1,1 = 2,2 fois le prix habituel.

Les tokens envoyés comprennent le cache, et toute la requête passe au prix majoré. Quand Claude répond en plusieurs étapes internes (`iterations`), chaque étape est jugée seule : seules celles qui dépassent le seuil sont majorées. Ces règles ont été relevées sur les pages d'Anthropic, d'OpenAI et de Google le 2 décembre 2026. Elles sont dans `Sources/Ember/Resources/price-rules.json`, avec les modèles facturés au prix d'un autre. Une copie vient avec l'app, et Ember télécharge la version publiée sur GitHub en même temps que les prix de models.dev : un nouveau modèle ou un changement de règle ne demande pas de mise à jour d'Ember. Le fichier téléchargé n'est gardé que s'il est signé avec la clé des mises à jour, valide et plus récent (champ `updated`) que celui utilisé ; sinon Ember garde ses règles. Elles ne s'appliquent ni à tes prix personnalisés, ni aux prix intégrés ou de même famille (≈). Quelques limites :

- Codex : la taille d'une requête n'est connue que si une seule requête a eu lieu depuis le total précédent dans le journal. Sinon, la majoration des requêtes longues n'est pas appliquée ;
- l'usage estimé garde le prix habituel, comme celui des journaux supprimés avant cette version d'Ember ;
- Claude : la réduction Batch (− 50 %) n'est pas appliquée, car Claude Code n'utilise jamais ce mode ;
- Gemini : les tokens d'outils ne comptent pas dans le seuil, car la documentation de Google ne précise pas ce point. Gemini CLI utilise le cache implicite, dont le stockage est gratuit ; seul le cache explicite, absent de Gemini CLI, se paie à l'heure.

**Modèles Gemini redirigés :** depuis le 1er décembre 2026, l'API Gemini redirige Gemini 2.5 Pro vers Gemini 3.8 Flash, et Gemini 2.5 Flash vers Gemini 3.5 Flash-Lite, et les facture au prix de ces modèles. Ember fait de même à partir de ce jour, selon le calendrier du Mac, et suit leurs changements de prix. L'usage d'avant garde son prix. Le nom affiché reste celui du journal, et le prix que tu as fixé pour un modèle redirigé reste prioritaire. Google ne précise ni l'heure du changement ni s'il vaut aussi pour Vertex AI ou toutes les connexions de Gemini CLI : Ember l'applique partout.

Pour corriger un prix, clique sur **Ouvrir…** dans cette page, modifie le fichier, puis clique sur **Recharger** : pas besoin de relancer Ember. Les valeurs sont en USD par million de tokens, et le nom du modèle est insensible à la casse :

```json
{
  "mon-modele": [3.0, 15.0, 0.30, 3.75]
}
```

Dans l'ordre : entrée, sortie, lecture du cache, écriture du cache.

Le prix d'écriture est celui du **cache de 5 minutes**. Quand Claude Code garde le cache **une heure**, Ember multiplie ce prix par 1,6, soit 2 × le prix d'entrée aux tarifs d'Anthropic. N'indique donc pas toi-même le prix d'une heure.

## Développement

**Prérequis :** macOS 14 ou plus récent, avec Xcode ou les Command Line Tools (Swift 6).

Compiler l'app :

```bash
./scripts/build_app.sh
```

La lancer :

```bash
open build/Ember.app
```

Lancer les tests :

```bash
./scripts/test.sh
```

`build_app.sh` compile en release (`-Osize`, binaire nettoyé) et signe l'app en ad-hoc. `test.sh` lance la suite swift-testing : prix (dont les requêtes longues, le mode rapide et les suppléments), projections de quota, lecture des journaux de chaque agent, cache, export CSV et vérification des mises à jour. Les tests vérifient les textes français ; `EMBER_LANG=en` affiche l'app en anglais. GitHub Actions est configuré pour la lancer à chaque push sur `main` et pour chaque pull request, puis pour construire l'app Apple Silicon et vérifier qu'elle calcule le bon coût d'un journal fictif (`.github/workflows/tests.yml`).

<details>
<summary><b>Variables de compilation</b></summary>

<br>

Ces variables s'appliquent à `build_app.sh`, et donc aussi à `release.sh`.

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `VERSION` | dernier tag git (sans `v`) | `CFBundleShortVersionString` |
| `BUILD_NUMBER` | nombre de commits | `CFBundleVersion` |
| `BUNDLE_ID` | `local.ember.app` | identifiant du bundle |
| `SIGN_IDENTITY` | `-` (ad-hoc) | identité de signature, ex. `Developer ID Application: …` (active le runtime durci) |
| `ARCHS` | architecture de la machine | ex. `"arm64"` |

</details>

<details>
<summary><b>Publier une version</b></summary>

<br>

```bash
VERSION=x.y.z ./scripts/release.sh
```

Le script refuse de construire si des changements ne sont pas commités, ou si la CI (`Tests`) n'est pas verte pour le commit en cours : pousse d'abord, attends que la CI passe. `SKIP_CI_CHECK=1` saute cette vérification, par exemple sans réseau.

Le script produit quatre fichiers dans `dist/`. **Les quatre doivent être joints à la Release GitHub :**

| Fichier | Rôle |
| --- | --- |
| `Ember-<version>.dmg` | installation manuelle |
| `Ember-<version>.zip` | archive de la mise à jour intégrée |
| `Ember-<version>.zip.sig` | signature Ed25519 du ZIP, obligatoire |
| `Ember-<version>.zip.sha256` | empreinte, utilisée seulement par les versions 0.4.2 et antérieures |

La mise à jour intégrée refuse tout ZIP dont la signature est absente ou invalide.

**Clé de signature :** elle ne quitte jamais la machine. Elle se trouve dans `~/.config/ember/update-signing.key`, ou à l'emplacement donné par `$EMBER_SIGNING_KEY`. La clé publique correspondante est intégrée dans `Updater.swift`.

- Pour la créer, une seule fois : `swift scripts/sign_update.swift genkey`.
- Sauvegarde-la : sans elle, les copies déjà installées ne peuvent plus se mettre à jour.

**Règles de prix :** pour changer `price-rules.json`, avance son champ `updated` au jour du relevé, puis signe-le : `swift scripts/sign_update.swift sign Sources/Ember/Resources/price-rules.json`. Commite le fichier et son `.sig` ensemble. Dès qu'ils sont sur `main`, les copies installées les reçoivent sous un jour. Un test échoue si le fichier a changé sans être signé à nouveau.

**Notarisation** (facultative) : elle évite l'avertissement de macOS au premier lancement. Elle demande un compte Apple Developer payant, un certificat « Developer ID Application » dans le trousseau, ainsi que `notarytool` et `stapler`.

1. Crée une fois un profil (`notarytool` demande le mot de passe d'app et le garde dans le trousseau) :
   ```bash
   xcrun notarytool store-credentials <profil> --apple-id <id> --team-id <équipe>
   ```
2. Puis, à chaque version :
   ```bash
   SIGN_IDENTITY="Developer ID Application: Nom (TEAMID)" NOTARY_PROFILE=<profil> VERSION=x.y.z ./scripts/release.sh
   ```

Le script vérifie l'identité avant de compiler. Il signe et fait notariser l'app, puis le DMG, et s'arrête si Apple en refuse un.

</details>

<details>
<summary><b>Options de débogage</b></summary>

<br>

| Commande | Effet |
| --- | --- |
| `Ember --dump` | affiche les totaux lus pour chaque agent |
| `Ember --live` | lit une fois le quota Claude avec Claude Code |
| `Ember --snapshot <dossier>` | rend en PNG les écrans principaux, les 4 styles de graphique, les réglages, les filtres, l'export et les sessions |
| `Ember --open-settings --settings-pane data` | ouvre directement une page des Réglages |
| `EMBER_LANG=en` ou `fr` | force la langue de l'app |

Le logo se régénère avec `swift scripts/make_icon.swift && ./scripts/make_icns.sh`.

</details>

<details>
<summary><b>Structure du projet</b></summary>

<br>

| Chemin | Rôle |
| --- | --- |
| `Sources/Ember/Providers/` | lecteurs par agent et découverte automatique |
| `Sources/Ember/Store.swift` | état, rafraîchissement, alertes |
| `Sources/Ember/Notifier.swift` | envoi des notifications et petits types utilisés par le Store |
| `Sources/Ember/MenuBarState.swift` | contenu de la barre des menus |
| `Sources/Ember/Filters.swift` | période et filtres des pages et de l'export, tri et recherche des sessions |
| `Sources/Ember/SessionNotes.swift` | titres des conversations et commande pour en reprendre une |
| `Sources/Ember/SavedView.swift` | page et période gardées à la fermeture |
| `Sources/Ember/Compare.swift` | comparaison avec la période précédente |
| `Sources/Ember/Projects.swift` | noms des projets, distingués par leur dossier |
| `Sources/Ember/ProjectBudgets.swift` | budgets mensuels par projet |
| `Sources/Ember/WeekReport.swift` | bilan de la semaine |
| `Sources/Ember/UnusualDay.swift` | alerte de journée inhabituelle |
| `Sources/Ember/Hidden.swift` | agents et projets masqués |
| `Sources/Ember/Export.swift` | export CSV |
| `Sources/Ember/HotKey.swift` | raccourci clavier global |
| `Sources/Ember/Forecast.swift` | projection du mois par jour de semaine et fourchette |
| `Sources/Ember/Quota.swift` | modèle et calculs de quota (rythme, projection) |
| `Sources/Ember/LiveClaude.swift` | lecture du quota Claude en direct, avec Claude Code |
| `Sources/Ember/Design/` | couleurs, espacements, cartes, sections repliables, infobulle des graphiques |
| `Sources/Ember/QuotaViews.swift` | courbes, cartes, infobulles |
| `Sources/Ember/SpendChart.swift` | graphique de dépense (4 styles) |
| `Sources/Ember/SpendHeatmap.swift` | calendrier de la dépense et détail de chaque jour |
| `Sources/Ember/Rankings.swift` | classements des modèles et des projets, répartition des tokens |
| `Sources/Ember/WeekChart.swift` | mini-graphique des 7 derniers jours |
| `Sources/Ember/Components.swift` | tuiles, sections, sessions et autres éléments communs |
| `Sources/Ember/MenuBarView.swift` | fenêtre de la barre des menus |
| `Sources/Ember/DashboardView.swift` | tableau de bord et navigation |
| `Sources/Ember/Screens.swift` | vue d'ensemble et pages par agent |
| `Sources/Ember/SettingsView.swift` | fenêtre des Réglages et ses éléments communs |
| `Sources/Ember/SettingsGeneralPanes.swift` | Réglages › Général et Barre des menus |
| `Sources/Ember/SettingsAlertsPanes.swift` | Réglages › Alertes et Compte Claude |
| `Sources/Ember/SettingsDataPanes.swift` | Réglages › Données et prix, Sources, À propos |
| `Sources/Ember/Pricing.swift` | résolution des prix (personnalisé, models.dev, intégré, famille) |
| `Sources/Ember/SpecialPrice.swift` | prix des requêtes longues, du mode rapide, des suppléments et des modèles redirigés |
| `Sources/Ember/PriceRules.swift` | règles de prix signées : lecture, vérification et téléchargement |
| `Sources/Ember/PriceBook.swift` | historique des prix et téléchargement depuis models.dev |
| `Sources/Ember/Updater.swift` | mise à jour intégrée (signature Ed25519, retour arrière) |
| `Sources/Ember/ReleaseNotes.swift` | notes de version affichées avant une mise à jour |
| `Sources/Ember/Lang.swift` | langue de l'app (français ou anglais) |
| `Sources/Ember/Debug.swift` | `--dump`, `--live` et `--snapshot` |
| `Tests/EmberTests/` | tests swift-testing, un fichier par domaine (prix, quota, lecture, stockage, mises à jour…) |

</details>

## Crédits

Prix des modèles fournis par [models.dev](https://models.dev).

Ember est un projet indépendant, sans lien avec Anthropic, OpenAI, Google, Amazon ou Anysphere. Les noms des agents appartiennent à leurs propriétaires respectifs.
