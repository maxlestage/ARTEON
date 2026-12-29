// Une page restée ouverte passe d'elle-même à la nouvelle version du site : ses expositions, ses textes, ses
// chiffres. Jamais pendant une visite en 3D, une lecture ou une saisie : elle attend un moment tranquille.

const balise = document.querySelector("meta[name=arteon-version]"), ici = balise.content;
const lire = () => fetch(new URL("version.json", import.meta.url), { cache: "no-store" }).then((r) => (r.ok ? r.json() : null)).then((d) => d?.v ?? null).catch(() => null);
const memoire = (faire) => { try { return faire(sessionStorage); } catch { return null; } };
const CALME = 25_000;
let geste = Date.now(), neuve = null;
for (const e of ["pointerdown", "keydown", "scroll", "input"]) addEventListener(e, () => { geste = Date.now(); }, { passive: true, capture: true });

/** Rien en cours que l'on perdrait : ni visite, ni œuvre ouverte, ni texte en train d'être écrit. */
const tranquille = () => !document.querySelector("dialog[open], iframe, .is-free, .is-fullscreen") && !document.activeElement?.matches("input, textarea, select")
  && (document.hidden || Date.now() - geste > CALME);

function passer() {
  if (!neuve || !tranquille()) return;
  memoire((m) => m.setItem("arteon-neuf", neuve));
  location.reload();
}

async function verifier() {
  const v = await lire();
  // La même version ne se redemande qu'une fois : le réseau peut garder l'ancienne page quelques minutes.
  if (v && v !== ici && memoire((m) => m.getItem("arteon-neuf")) !== v) neuve = v;
  passer();
}

if (memoire((m) => m.getItem("arteon-neuf")) === ici) {
  memoire((m) => m.setItem("arteon-neuf", ""));
  const annonce = Object.assign(document.createElement("div"), { className: "arteon-neuf", textContent: balise.dataset.texte });
  annonce.setAttribute("role", "status");
  document.body.append(annonce);
  setTimeout(() => { annonce.style.opacity = 0; }, 5000);
  setTimeout(() => annonce.remove(), 6000);
}
verifier();
setInterval(verifier, 3 * 60_000);
setInterval(passer, 5000);
document.addEventListener("visibilitychange", () => (document.hidden ? passer() : verifier()));
addEventListener("online", verifier);
