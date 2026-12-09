# Installation du SDLC (moteur « Harry ») et branchement de l'app todo

> **Pour qui** : un·e collègue sur un poste **Windows** (Git Bash) qui veut dérouler le cycle complet
> (`/full-spec` → gate signée → `/implement` → déploiement local → recette) sur cette app.
> **Testé** : Windows 11, Git Bash, Python 3.13, Node 26, Edge 158. **Non testé** : Linux, macOS.
> Les outils de base (Git, Node, Python, Claude Code) s'installent comme dans
> [formation-prerequis.md](formation-prerequis.md) §1 ; ce document ne couvre que le SDLC.

Trois dépôts, à ranger **côte à côte** dans un même dossier :

| Dépôt | Rôle |
|---|---|
| `harry-sdlc-local` | le **moteur** : la commande `sdlc`, les agents, les commandes `/scope`… (identique pour tous les projets) |
| `harry-claude-training-sample` | le **code** de l'app, avec les skills `local-run` et `recette-ui-todo` |
| `harry-claude-training-sample-sdlc-local` | la **donnée** du projet (PRD, specs, verdicts, journaux) : créé à l'étape 3 |

## 0. Prérequis
- **Git for Windows** (fournit Git Bash : tout se tape dans Git Bash, pas dans PowerShell).
- **Python 3.11 ou plus, dans le `PATH`** : à l'installation, cocher « Add python.exe to PATH ». Rien à mettre dans
  `.bashrc`. La version du Microsoft Store ou celle de python.org conviennent (le moteur cherche `python3`, puis
  `python`, puis `py -3`).
- **Node LTS** et **Edge ou Chrome** : seulement pour la recette UI (étape 3).
- **Claude Code**.

Vérification, dans un Git Bash neuf : `git --version && python --version`.

## 1. Installer le moteur
```bash
git clone https://github.com/harry-agentic-factory/harry-sdlc-local.git
cd harry-sdlc-local
bash scripts/install-copy.sh        # copie agents, commandes, skills dans ~/.claude et pose la commande `sdlc`
cd ..
```
Ouvrir un **nouveau** Git Bash, puis `sdlc --version` (attendu : `0.10.0-dev+…`).

> **Tant que la PR « fix(recette): api_get sous Git Bash » n'est pas fusionnée** (à retirer ensuite) : cloner plutôt
> `git clone --branch fix/recette-api-get-git-bash https://github.com/younesbz/harry-sdlc-local.git`.

Ne pas déplacer ni supprimer ce dossier : la commande `sdlc` y pointe.

## 2. Récupérer le dépôt de code
```bash
git clone https://github.com/harry-agentic-factory/harry-claude-training-sample.git
```

## 3. Créer le projet SDLC et le brancher sur les skills
```bash
cd harry-claude-training-sample
sdlc init-project TRAIN --path ../harry-claude-training-sample-sdlc-local --repos harry-claude-training-sample
python3 .claude/skills/local-run/scripts/configure_sdlc.py --data ../harry-claude-training-sample-sdlc-local
(cd .claude/skills/recette-ui-todo/scripts && npm ci)      # 8 Mo, aucun navigateur téléchargé
```
`configure_sdlc.py` remplit `sdlc.config.json` (où sont les dépôts, comment déployer, comment recetter) : il n'y a
**rien à éditer à la main**. Il ne remplace jamais une valeur différente sans `--force`, et garde un `.bak`.

## 4. Vérifier
```bash
sdlc --project TRAIN deploy-target harry-claude-training-sample --env dev    # "skill": "local-run"
bash .claude/skills/local-run/scripts/local-run.sh start "$PWD"              # API :8100, UI :5180 (1 à 2 min la 1re fois)
bash .claude/skills/local-run/scripts/local-run.sh status                    # "ok": true, "healthy": true
bash .claude/skills/local-run/scripts/local-run.sh stop
```

## 5. Travailler
Ouvrir Claude Code **dans le dépôt de code**, puis : `/full-spec <besoin>` (PRD, découpage, specs) → la revue de la gate
feature, **que tu signes avec ton nom** (un agent ne signe jamais) → `/implement <STORY>` → déploiement local →
recette (agent `recetteur` ; la partie UI : `node .claude/skills/recette-ui-todo/scripts/ui_recette.mjs`).
Tant que les skills ne sont pas sur `main`, créer le worktree d'une story avec
`sdlc --project TRAIN worktree <STORY> --branch feat/<STORY> --base <branche qui contient les skills>`.

## 6. Mettre à jour
Les fichiers installés sont des **copies** : après chaque `git pull` du moteur, relancer l'installation.
```bash
cd harry-sdlc-local && git pull && bash scripts/install-copy.sh
```

## 7. Dépannage
| Symptôme | Cause et remède |
|---|---|
| `sdlc: command not found` | ouvrir un **nouveau** Git Bash (l'installeur ajoute `~/.local/bin` au `PATH` dans `~/.bashrc`) |
| `sdlc: aucun interpréteur Python dans le PATH` | installer Python 3.11+ avec « Add to PATH », ou `export SDLC_PYTHON=/c/chemin/vers/python.exe` dans `~/.bashrc` |
| `sdlc: Python 3.11 ou plus est requis ; trouvé : python3 (3.9.6)` | installer une version plus récente, ou la désigner avec `SDLC_PYTHON` |
| `port 8100 … occupé par un autre programme` | un autre programme tient le port : l'arrêter, ou `API_PORT` / `UI_PORT` (et `--api-port` / `--ui-port` de `configure_sdlc.py`) |
| Recette UI : « navigateur msedge introuvable ou non lançable » | Edge/Chrome absent, ou `HOME` / `USERPROFILE` modifiés dans le terminal : les rétablir ; Chrome : `--channel chrome` |
| `api_get.py` : « chemin réécrit par Git Bash » | écrire `--path todos/stats` **sans `/` initial** (Git Bash réécrit un argument qui commence par `/`) |
| `configure_sdlc.py` signale un conflit | une valeur différente est déjà dans le manifest : la garder, ou relancer avec `--force` (copie dans `sdlc.config.json.bak`) |
| Une story ne trouve pas le skill `local-run` | son worktree part de `main`, qui ne l'a pas encore : utiliser `--base` (étape 5) |
