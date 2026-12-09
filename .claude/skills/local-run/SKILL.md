---
name: local-run
description: Déploie la branche d'une story sur l'environnement `dev` LOCAL, SANS Docker — API uvicorn et UI Vite lancées comme simples processus sur la machine (API :8100, UI :5180, base SQLite propre à l'environnement). À charger par l'agent deployer quand `sdlc deploy-target harry-claude-training-sample --env dev` rend `"skill": "local-run"`. Ne pas confondre avec `local-deploy`, qui passe par docker compose.
---

# Déployer en local, sans Docker

L'environnement `dev` est fait de **deux processus** lancés depuis le code de la story, sur des **ports propres à
l'environnement** (API `:8100`, UI `:5180`) et avec **sa propre base SQLite**. Un lancement manuel du développeur
(`uvicorn` sur `:8000`, `npm run dev` sur `:5173`) n'est jamais touché.

## Obtenir la cible — jamais en dur

```bash
sdlc --project TRAIN deploy-target harry-claude-training-sample --env dev
```

Elle rend `script` (chemin **relatif au code déployé**), `api`, `ui`, `health`.

## Procédure

1. **Le code à déployer** est le **worktree de la story** (branche `feat/<STORY>`) que l'orchestration t'a donné —
   jamais le dépôt principal, jamais `main`. Il doit être propre, et tu notes son commit :
   ```bash
   git -C <worktree> status --porcelain        # vide, sinon le code déployé ≠ un commit
   git -C <worktree> rev-parse HEAD             # le SHA attendu
   ```
2. **Déployer** — le script est celui **du worktree** (le skill suit la branche) :
   ```bash
   bash <worktree>/.claude/skills/local-run/scripts/local-run.sh start <worktree>
   ```
   Il arrête la version en place, refuse si un port est tenu par **un autre** programme, installe `.venv` et
   `node_modules` d'un worktree neuf (une à deux minutes la première fois), lance l'API puis l'UI, attend leur
   santé. Sortie : une ligne JSON `{"ok": true, "version": "<sha>", "branch", "api", "ui", "logs"}`.
3. **Preuve** : `version` **=** le SHA de l'étape 1. Sinon : échec, ne conclus pas `ok`.
4. **Vérifier** : `bash <worktree>/.claude/skills/local-run/scripts/local-run.sh status` → `"ok": true, "healthy": true`.
5. **Écrire `deploy.md`** : SHA déployé, branche, URLs API et UI, résultat de `status`, dossier des logs.

## En cas d'échec

- `"ok": false` → lis `note`, puis les logs du dossier `logs` (`backend.log[.err]`, `frontend.log[.err]`, `install.log`).
- `port … occupé par un autre programme` : **ne tue rien toi-même**. Rends `{ok:false, note}` : c'est à l'humain.
- **Rollback** : redéploie le commit précédent (worktree remis sur ce SHA, puis `start`), ou `stop`.

## Bon à savoir

- État de l'environnement : `~/.local/state/harry-claude-training-sample/dev/` (pids, logs, `todo.db`). La base
  survit aux redéploiements ; pour repartir de zéro : `stop`, puis supprimer `todo.db`.
- Ports et dossier d'état changeables : `API_PORT`, `UI_PORT`, `DEPLOY_STATE_DIR`.
- Pas de Docker, pas de merge, pas de `main`, pas de prod.
