---
name: recette-ui-todo
description: Complément PROJET du skill `recette-ui` du moteur pour l'app todo : un script qui rejoue la recette UI de la feature « N restante(s) » (AC3 à AC5 de TRAIN-1-1) dans le navigateur DÉJÀ installé (Edge ou Chrome), sans le MCP Playwright. À charger avec `recette-ui` quand les outils `mcp__playwright__*` ne sont pas disponibles dans la session.
---

# Recette UI de l'app todo, sans MCP Playwright

La **procédure** de recette UI (verrou, anti-flaky, `acceptance.md`, verdict par AC) est celle du skill `recette-ui` du
moteur : ce skill-ci ne la redit pas. Il apporte ce qui est propre à ce projet, selon le principe « générique dans le
moteur, spécifique dans le projet » : les sélecteurs de l'app et un script exécutable **sans** `mcp__playwright__*`.

## Prérequis (une fois)

```bash
cd .claude/skills/recette-ui-todo/scripts && npm ci     # playwright-core seul, ~8 Mo, AUCUN navigateur téléchargé
```
Un navigateur installé : Edge (défaut, présent sur Windows) ou Chrome (`--channel chrome`).

## Lancer

```bash
node .claude/skills/recette-ui-todo/scripts/ui_recette.mjs [--ui http://localhost:5180] [--api http://localhost:8100] [--channel msedge]
```
Les valeurs par défaut sont celles de l'environnement `dev` local (`sdlc deploy-target … --env dev` : `ui`, `api`).

- Rejoue **AC3, AC4, AC5** de `spec-func.md` ; à **chaque** étape, ce qui est lu à l'**écran** (`role=status`) est
  comparé à `remaining` de `GET /todos/stats`.
- Sortie : **une ligne JSON** `{ok, browser, results:[{ac, status, expected, obtained, steps}]}`, `status` ∈
  `PASS-LIVE | FAIL`. Code 0 si tout passe, 1 sinon, 2 si l'environnement ou le navigateur est injoignable.
- Il supprime les tâches qu'il crée (par préfixe de titre `recette UI` / `recette AC5`), même après un plantage.
- À reprendre tel quel dans `acceptance.md` (`obtained` = la valeur lue) ; un `FAIL` appelle un bundle repro
  (étape, valeur à l'écran, valeur de l'API).

## Ce que le script ne couvre pas
AC1 et AC2 (API seule) : `api_get.py` du skill `recette` et un script `urllib`. Le script ne prouve **que** ce que
voit un navigateur : la version déployée se vérifie avant, avec `local-run.sh status`.
