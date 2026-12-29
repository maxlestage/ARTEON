// Les chiffres exacts de l'accueil : les œuvres libres et leurs artistes, comptés comme le fait la page en
// direct (public/direct/listes.js), d'après les listes de la branche « listes ».
//
//   git fetch --depth 1 origin listes && git archive FETCH_HEAD | tar -x -C <listes>
//   node outils/chiffres.mjs <listes> public/direct/chiffres.json

import fs from "node:fs";
import path from "node:path";
import { classeur, cleArtiste, INCONNU, morceaux, oeuvre } from "../public/direct/listes.js";

const [listes, sortie] = process.argv.slice(2), ici = path.dirname(sortie);
const lire = (f) => JSON.parse(fs.readFileSync(f, "utf8"));
const plan = lire(path.join(ici, "moisson.json")), alias = lire(path.join(ici, "alias.json")), ranger = classeur({});
const artistes = new Set();
let oeuvres = 0, attendues = 0, musees = 0;
for (const m of plan.musees) {
  const local = (adresse) => path.join(listes, adresse.split("/listes/")[1]);
  const n = fs.existsSync(local(m.etat)) ? lire(local(m.etat))[m.cle]?.oeuvres ?? 0 : 0;
  if (!n) continue;
  attendues += n;
  musees++;
  for (const adresse of morceaux(m, n)) {
    if (!fs.existsSync(local(adresse))) continue;
    const lue = lire(local(adresse));
    for (const fiche of m.liste ? lue[m.liste] : lue) {
      const o = oeuvre(fiche, m, ranger);
      if (!o) continue;
      oeuvres++;
      if (o.artiste !== INCONNU) artistes.add(cleArtiste(o.artiste, alias));
    }
  }
}
if (!oeuvres) throw new Error("aucune œuvre dans les listes");
fs.writeFileSync(sortie, JSON.stringify({ oeuvres, artistes: artistes.size, musees, attendues }));
console.log(`✓ ${oeuvres} œuvres, ${artistes.size} artistes, ${musees} musées`);
