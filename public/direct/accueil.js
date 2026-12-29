// L'accueil en direct : le nombre d'œuvres et de musées d'après les listes du jour, et ce qui vient
// d'arriver. Tout se remet à jour seul, sans recharger la page (listes.js).

import { lireEtats, lirePlan } from "./listes.js";

const bloc = document.getElementById("direct");
const textes = JSON.parse(bloc.dataset.textes), langue = document.documentElement.lang;
const propres = Number(bloc.dataset.oeuvres);
const nombre = (n) => n.toLocaleString(langue);
const dire = (cle, ...v) => v.reduce((t, x) => t.replace("#", () => x), textes[cle]);
const chiffre = document.querySelector("[data-direct=oeuvres]"), etiquette = bloc.querySelector(".direct-texte"), detail = bloc.querySelector(".direct-detail");
const calme = matchMedia("(prefers-reduced-motion: reduce)").matches;
let montre = propres, plan = null, avant = null;

/** Le chiffre monte jusqu'à sa nouvelle valeur. */
function compter(but) {
  if (calme || document.hidden) { montre = but; chiffre.textContent = nombre(but); return; }
  const de = montre, debut = performance.now();
  const pas = (t) => {
    const k = Math.min(1, (t - debut) / 1400), v = Math.round(de + (but - de) * (1 - (1 - k) ** 3));
    montre = v;
    chiffre.textContent = nombre(v);
    if (k < 1) requestAnimationFrame(pas);
  };
  requestAnimationFrame(pas);
}

async function verifier() {
  bloc.dataset.etat = "cherche";
  try {
    plan ??= await lirePlan();
    const etats = await lireEtats(plan), total = [...etats.values()].reduce((s, e) => s + e.oeuvres, 0);
    const noms = new Map(plan.musees.map((m) => [m.cle, m.nom]));
    // Ce qui a changé depuis la dernière visite, gardée dans ce navigateur.
    let garde = avant;
    try { garde ??= JSON.parse(localStorage.getItem("arteon-direct")); } catch { /* navigation privée */ }
    const arrivees = garde ? [...etats].map(([cle, e]) => [cle, e.oeuvres - (garde[cle] ?? 0)]).filter(([, n]) => n > 0).sort((a, b) => b[1] - a[1]) : [];
    const plus = arrivees.reduce((s, [, n]) => s + n, 0);
    avant = Object.fromEntries([...etats].map(([cle, e]) => [cle, e.oeuvres]));
    try { localStorage.setItem("arteon-direct", JSON.stringify(avant)); } catch { /* navigation privée */ }
    compter(propres + total);
    const dernier = [...etats].sort((a, b) => String(b[1].date).localeCompare(String(a[1].date)))[0];
    etiquette.textContent = plus ? dire("arrivees", nombre(plus)) : dire("musees", nombre(etats.size));
    detail.textContent = plus ? arrivees.slice(0, 3).map(([cle, n]) => `${noms.get(cle)} +${nombre(n)}`).join(" · ")
      : dire("jour", new Date(dernier[1].date).toLocaleDateString(langue, { day: "numeric", month: "long" }));
    bloc.dataset.etat = "direct";
  } catch {
    bloc.dataset.etat = "horsligne";
    etiquette.textContent = textes.horsligne;
    detail.textContent = "";
  }
}

verifier();
setInterval(() => { if (!document.hidden) verifier(); }, 5 * 60_000);
document.addEventListener("visibilitychange", () => { if (!document.hidden) verifier(); });
addEventListener("online", verifier);
