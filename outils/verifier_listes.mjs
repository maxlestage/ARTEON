// Le site ne garde aucune copie des œuvres du monde : il les relit dans les listes, et leurs images chez les musées.
// Ce contrôle, avant chaque publication, assure que tout peut être retéléchargé :
//   - chaque musée a sa liste, avec tous ses morceaux et le nombre d'œuvres annoncé (sinon : échec) ;
//   - chaque œuvre a l'adresse de son image (sinon : échec) ;
//   - une image par musée est demandée pour de vrai ; celles qui ne viennent pas sont relevées.
//
//   node outils/verifier_listes.mjs <listes> public/direct

import fs from "node:fs";
import path from "node:path";
import { morceaux, oeuvre } from "../public/direct/listes.js";

const [listes, ici] = process.argv.slice(2);
const lire = (f) => JSON.parse(fs.readFileSync(f, "utf8"));
const local = (adresse) => path.join(listes, adresse.split("/listes/")[1]);
const fautes = [], tirees = [];
let total = 0, vides = 0;
for (const m of lire(path.join(ici, "moisson.json")).musees) {
  const n = fs.existsSync(local(m.etat)) ? lire(local(m.etat))[m.cle]?.oeuvres ?? 0 : 0;
  if (!n) { vides++; continue; }
  let recues = 0, tiree = null, vues = 0;
  for (const adresse of morceaux(m, n)) {
    if (!fs.existsSync(local(adresse))) { fautes.push(`${m.cle} : morceau absent ${adresse}`); continue; }
    const lue = lire(local(adresse)), liste = m.liste ? lue[m.liste] : lue;
    recues += liste.length;
    for (const fiche of liste) {
      const o = oeuvre(fiche, m, null);
      if (!o) continue;
      if (!/^https:\/\/[^{}]+$/.test(o.vignette)) fautes.push(`${m.cle} : ${o.id} sans adresse d'image`);
      if (Math.random() < 1 / ++vues) tiree = o.vignette;
    }
  }
  if (recues !== n) fautes.push(`${m.cle} : ${recues} fiches au lieu de ${n}`);
  if (tiree) tirees.push([m.cle, tiree]);
  total += recues;
}
console.log(`${total} fiches dans ${tirees.length} listes (${vides} musée sans œuvre pour l'instant)`);
if (fautes.length || !total) { console.error("✖ " + fautes.slice(0, 30).join("\n  ")); process.exit(1); }

const venues = [], refusees = [];
const agent = "Mozilla/5.0 (compatible; ARTEON; +https://github.com/maxlestage/ARTEON)";
const demander = async ([cle, adresse]) => {
  for (let essai = 0; essai < 2; essai++) {
    const r = await fetch(adresse, { headers: { "user-agent": agent }, signal: AbortSignal.timeout(20_000) }).catch(() => null);
    r?.body?.cancel();
    if (r?.ok && !/html/.test(r.headers.get("content-type") ?? "")) return venues.push(cle);
    await new Promise((ok) => setTimeout(ok, 3000));
  }
  refusees.push(cle);
};
// Wikimedia veut qu'on aille doucement ; les autres musées, ensemble.
const commons = tirees.filter(([, a]) => a.includes("wikimedia.org")), autres = tirees.filter(([, a]) => !a.includes("wikimedia.org"));
await Promise.all([Promise.all(autres.map(demander)), (async () => { for (const t of commons) { await demander(t); await new Promise((ok) => setTimeout(ok, 250)); } })()]);
console.log(`✓ tout est retéléchargeable : ${venues.length} images reçues sur ${tirees.length} musées`);
if (refusees.length) console.log(`::warning::images refusées à cette machine : ${refusees.join(", ")}`);
