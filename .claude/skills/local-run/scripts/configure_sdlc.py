#!/usr/bin/env python3
"""configure_sdlc.py -- branche les skills `local-run` et `recette-ui-todo` sur le SDLC, sans éditer de JSON à la main.

    python3 .claude/skills/local-run/scripts/configure_sdlc.py --data <dépôt data du projet> [--dry-run] [--force]

`<dépôt data>` = le dossier créé par `sdlc init-project` (celui qui contient `sdlc.config.json`). Le script lit ce
manifest, y ajoute ce qui manque pour que l'agent `deployer` déploie en local sans Docker et que l'agent `recetteur`
sache où tester, puis écrit le résultat. Le dépôt de code est celui où se trouve ce script : rien à lui indiquer.

Ce qu'il pose (clés déjà présentes et identiques : laissées telles quelles) :
  reposRoot                     le dossier PARENT de ce dépôt de code (le moteur y résout les dépôts par leur nom)
  repos / roles                 ce dépôt, avec le rôle `code`
  deploy.<repo>.environments    dev = skill local-run (API :8100, UI :5180), integration = alias de dev
  recette.<repo>                API et UI de l'environnement dev, et le script de recette UI

Une valeur déjà présente et DIFFÉRENTE n'est jamais écrasée sans --force : elle est signalée. Une copie
`sdlc.config.json.bak` est faite avant toute écriture. Sortie : une ligne JSON ; code 0 si ok, 1 si une valeur
diffère (relancer avec --force pour l'écraser), 2 si le dépôt data est introuvable. Stdlib seule.
"""
from __future__ import annotations

import argparse
import json
import shutil
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[4]           # scripts → local-run → skills → .claude → <dépôt de code>
NAME = REPO.name
API_PORT, UI_PORT = 8100, 5180


def wanted(api_port: int, ui_port: int) -> dict:
    api, ui = f"http://localhost:{api_port}", f"http://localhost:{ui_port}"
    return {
        "reposRoot": REPO.parent.as_posix(),
        "roles": {NAME: "code"},
        "deploy": {NAME: {"environments": {
            "dev": {"skill": "local-run", "label": "dev", "autoDeploy": True,
                    "script": ".claude/skills/local-run/scripts/local-run.sh",
                    "api": api, "ui": ui, "health": f"{api}/health"},
            "integration": "dev"}}},
        "recette": {NAME: {"tool": "api", "health": "/health", "auth": "none", "environments": {"dev": {
            "baseUrl": api, "uiUrl": ui,
            "versionCheck": 'bash <worktree>/.claude/skills/local-run/scripts/local-run.sh status  ->  "commit" doit etre le HEAD de la branche de la story',
            "uiScript": f"{NAME}/.claude/skills/recette-ui-todo/scripts/ui_recette.mjs"}}}},
    }


def merge(cfg: dict, want: dict, force: bool, path: str = "") -> tuple[list[str], list[str]]:
    """Ajoute à `cfg` ce qui manque. Renvoie (ajouté, en conflit). Une valeur différente reste sauf `force`."""
    added, conflicts = [], []
    for key, val in want.items():
        here = f"{path}.{key}" if path else key
        cur = cfg.get(key)
        if key not in cfg or cur in (None, "", {}):
            cfg[key] = val
            added.append(here)
        elif isinstance(val, dict) and isinstance(cur, dict):
            a, c = merge(cur, val, force, here)
            added += a
            conflicts += c
        elif cur != val:
            if force:
                cfg[key] = val
                added.append(f"{here} (écrasé)")
            else:
                conflicts.append(f"{here} : {cur!r} ≠ {val!r}")
    return added, conflicts


def main() -> None:
    if hasattr(sys.stdout, "reconfigure"):    # Windows : la page de code de la console ne sait pas écrire « ≠ » ni les accents
        sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--data", required=True, help="dépôt data du projet (contient sdlc.config.json)")
    ap.add_argument("--api-port", type=int, default=API_PORT)
    ap.add_argument("--ui-port", type=int, default=UI_PORT)
    ap.add_argument("--dry-run", action="store_true", help="montre ce qui changerait, n'écrit rien")
    ap.add_argument("--force", action="store_true", help="écrase une valeur déjà présente et différente")
    a = ap.parse_args()

    cfg_path = Path(a.data).expanduser().resolve() / "sdlc.config.json"
    if not cfg_path.is_file():
        print(json.dumps({"ok": False, "note": f"pas de sdlc.config.json dans {cfg_path.parent} : "
                          "crée d'abord le projet avec `sdlc init-project <PREFIXE> --path <dossier> --repos " + NAME + "`"}, ensure_ascii=False))
        sys.exit(2)
    cfg = json.loads(cfg_path.read_text(encoding="utf-8"))

    added, conflicts = merge(cfg, wanted(a.api_port, a.ui_port), a.force)
    repos = cfg.setdefault("repos", {})
    if isinstance(repos, dict):
        if NAME not in repos:
            repos[NAME] = None
            added.append(f"repos.{NAME}")
    elif NAME not in repos:
        repos.append(NAME)
        added.append(f"repos[{NAME}]")

    if added and not a.dry_run:
        shutil.copyfile(cfg_path, cfg_path.with_name("sdlc.config.json.bak"))
        cfg_path.write_text(json.dumps(cfg, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    prefix = cfg.get("prefix", "<PREFIXE>")
    print(json.dumps({
        "ok": not conflicts, "prefix": prefix, "config": str(cfg_path), "dry_run": a.dry_run,
        "added": added or "rien : déjà à jour", "conflicts": conflicts,
        "verify": f"sdlc --project {prefix} deploy-target {NAME} --env dev",
    }, ensure_ascii=False))
    sys.exit(0 if not conflicts else 1)


if __name__ == "__main__":
    main()
