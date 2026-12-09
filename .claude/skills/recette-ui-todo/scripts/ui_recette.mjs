// ui_recette.mjs -- recette UI de la feature « N restante(s) » (TRAIN-1-1), sans MCP Playwright.
//
//   node ui_recette.mjs [--ui http://localhost:5180] [--api http://localhost:8100] [--channel msedge] [--headed]
//
// Pilote le navigateur DÉJÀ installé (Edge par défaut, `--channel chrome` pour Chrome) : aucun navigateur à
// télécharger. Rejoue AC3, AC4 et AC5 de spec-func.md sur l'environnement dev DÉPLOYÉ : à chaque étape, la valeur lue
// à l'ÉCRAN est comparée à `remaining` de GET /todos/stats. Les tâches créées sont supprimées à la fin.
//
// Sortie : UNE ligne JSON {ok, browser, results:[{ac, status, expected, obtained, steps?}]} ; code 0 si tout passe,
// 1 sinon, 2 si le navigateur ou l'environnement est injoignable. `status` ∈ PASS-LIVE | FAIL.
import { chromium } from "playwright-core";

const arg = (name, def) => { const i = process.argv.indexOf(name); return i > 0 ? process.argv[i + 1] : def; };
const UI = arg("--ui", "http://localhost:5180");
const API = arg("--api", "http://localhost:8100");
const CHANNEL = arg("--channel", "msedge");
const HEADED = process.argv.includes("--headed");
const STEP_TIMEOUT = 5000;

const results = [];
const created = [];            // ids des tâches créées, à supprimer
let browser;

const stats = async () => (await fetch(`${API}/todos/stats`)).json();
const post = async (title) => { const t = await (await fetch(`${API}/todos`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ title }) })).json(); created.push(t.id); return t; };
const patch = (id, done) => fetch(`${API}/todos/${id}`, { method: "PATCH", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ done }) });

const lineText = (page) => page.getByRole("status").innerText();
const parse = (t) => { const m = /^(\d+) restante\(s\)$/.exec(t.trim()); return m ? Number(m[1]) : null; };

// Attend que la ligne affiche `n`, puis renvoie ce qui est AFFICHÉ (pas ce qu'on attendait).
async function screenIs(page, n) {
  try { await page.waitForFunction((want) => document.querySelector("[role=status]")?.textContent.trim() === `${want} restante(s)`, n, { timeout: STEP_TIMEOUT }); } catch { /* on lit quand même */ }
  return parse(await lineText(page));
}

// Une étape = ce qu'on attendait, ce qui est à l'écran, ce que dit l'API ; réussie si les trois sont égaux.
async function step(page, label, want) {
  const screen = await screenIs(page, want);
  const api = (await stats()).remaining;
  return { step: label, expected: want, screen, api, ok: screen === want && api === want };
}

const verdict = (ac, steps, expected) => ({
  ac, status: steps.every((s) => s.ok) ? "PASS-LIVE" : "FAIL", expected,
  obtained: steps.map((s) => `${s.step}: écran=${s.screen} api=${s.api}`).join(" | "), steps,
});

async function main() {
  try { await fetch(`${API}/health`); } catch { return out({ ok: false, note: `API injoignable : ${API}` }, 2); }
  try { browser = await chromium.launch({ channel: CHANNEL, headless: !HEADED }); }
  catch (e) { return out({ ok: false, note: `navigateur « ${CHANNEL} » introuvable ou non lançable : ${String(e.message).split("\n")[0]}` }, 2); }
  const page = await (await browser.newContext()).newPage();
  try { await page.goto(UI, { waitUntil: "domcontentloaded", timeout: 15000 }); await page.getByRole("status").waitFor({ timeout: 15000 }); }
  catch { return out({ ok: false, browser: CHANNEL, note: `UI sans ligne role=status sur ${UI} (page cassée, ou version déployée sans la feature)` }, 1); }

  // AC3 — au chargement, la ligne = remaining de l'API.
  const r0 = (await stats()).remaining;
  results.push(verdict("AC3", [await step(page, "chargement", r0)], `« ${r0} restante(s) » = remaining de GET /todos/stats`));

  // AC4 — ajout, coche, décoche, suppression : R+1, R, R+1, R, à l'écran ET égal à l'API à chaque étape.
  const R = parse(await lineText(page)) ?? r0;
  const title = `recette UI ${Date.now()}`;
  const li = () => page.locator("li", { hasText: title });
  const s4 = [];
  await page.getByLabel("Nouvelle tâche").fill(title);
  await page.getByRole("button", { name: "Ajouter" }).click();
  s4.push(await step(page, "ajout", R + 1));
  await li().locator("input[type=checkbox]").click();
  s4.push(await step(page, "coche", R));
  await li().locator("input[type=checkbox]").click();
  s4.push(await step(page, "décoche", R + 1));
  await li().getByRole("button", { name: "✕" }).click();
  s4.push(await step(page, "suppression", R));
  results.push(verdict("AC4", s4, `R=${R} puis ${R + 1}, ${R}, ${R + 1}, ${R}, à l'écran = API à chaque étape`));

  // AC5 — filtre « Terminées » actif : la ligne reste remaining de l'API, avec au moins 1 restante.
  const a = await post(`recette AC5 faite ${Date.now()}`); await patch(a.id, true);
  await post(`recette AC5 restante ${Date.now()}`);
  await page.reload({ waitUntil: "domcontentloaded" });
  await page.getByRole("button", { name: "Terminées" }).click();
  const pressed = await page.getByRole("button", { name: "Terminées" }).getAttribute("aria-pressed");
  const want5 = (await stats()).remaining;
  const s5 = await step(page, "filtre Terminées actif", want5);
  s5.ok = s5.ok && pressed === "true" && want5 >= 1;
  results.push(verdict("AC5", [s5], `ligne = remaining de l'API (${want5}, ≥ 1) avec le filtre « Terminées » (aria-pressed=${pressed})`));

  const ok = results.every((r) => r.status === "PASS-LIVE");
  out({ ok, browser: CHANNEL, ui: UI, api: API, results }, ok ? 0 : 1);
}

async function cleanup() {
  try {   // tout ce que cette recette a créé, par l'API ou par l'écran, même après un plantage
    const all = await (await fetch(`${API}/todos`)).json();
    for (const t of all) if (/^recette (UI|AC5) /.test(t.title) || created.includes(t.id)) await fetch(`${API}/todos/${t.id}`, { method: "DELETE" });
  } catch { /* best effort */ }
  try { await browser?.close(); } catch { /* idem */ }
}

function out(payload, code) { process.stdout.write(JSON.stringify(payload) + "\n"); process.exitCode = code; }

main().catch((e) => out({ ok: false, note: `erreur inattendue : ${String(e.message).split("\n")[0]}` }, 2)).finally(cleanup);
