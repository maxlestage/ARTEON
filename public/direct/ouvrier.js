// L'ouvrier : reçoit les listes des musées dans un fil à part, les range et y cherche. La page
// (page.js) lui envoie { demande, … } et reçoit ce qui arrive, sans jamais se figer.
//
// En mémoire, chaque morceau ne garde que de quoi ranger et chercher ; les fiches montrées sont relues
// dans le cache, où les listes restent d'une visite à l'autre (compressées). Une liste n'est
// retéléchargée que si son contenu a changé.

import { classeur, cleArtiste, INCONNU, lireEtats, lirePlan, lireSections, morceaux, oeuvre, plier, sectionneur, siecle } from "./listes.js";

const CACHE = "arteon-listes-1";
// Les listes demandées en même temps.
const ENSEMBLE = 3;
let plan, ranger, musees, sections, tables;
/** Les listes connues, et leurs morceaux déjà lus. */
let etats = new Map();
const lots = new Map();
const comptes = { musees: new Map(), categories: new Map(), siecles: new Map(), themes: new Map(), techniques: new Map() };
/** Les artistes : leur rang d'après leur clé, et, par rang, leur nom et leur nombre d'œuvres. */
const rangs = new Map(), artistes = [];
let nArtistes = 0;
let recues = 0, file = [], actifs = 0, pause = false, dernier = null, depuis = 0;

const ajouter = (carte, cle, n = 1) => carte.set(cle, (carte.get(cle) ?? 0) + n);
const gzip = typeof CompressionStream !== "undefined";
const ouvrir = () => (globalThis.caches ? caches.open(CACHE).catch(() => null) : Promise.resolve(null));

/** Une liste : celle du cache si elle est toujours la bonne, sinon celle du dépôt, qui y entre. */
async function lire(adresse, empreinte) {
  const cache = await ouvrir(), cle = `${adresse}?contenu=${empreinte}`;
  const garde = await cache?.match(cle).catch(() => null);
  if (garde) {
    try { return await (gzip ? new Response(garde.body.pipeThrough(new DecompressionStream("gzip"))) : garde).json(); } catch { await cache.delete(cle); }
  }
  for (let essai = 0; ; essai++) {
    try {
      const r = await fetch(adresse, { cache: "no-cache" });
      if (!r.ok) throw new Error(r.status);
      const texte = await r.text();
      if (cache) {
        const corps = gzip ? await new Response(new Blob([texte]).stream().pipeThrough(new CompressionStream("gzip"))).blob() : texte;
        // Plus de place, ou navigation privée : on s'en passe.
        await cache.put(cle, new Response(corps)).catch(() => {});
      }
      return JSON.parse(texte);
    } catch (e) {
      if (essai === 2) throw e;
      await new Promise((ok) => setTimeout(ok, 1500 * (essai + 1)));
    }
  }
}

const libres = async (lot) => {
  const m = musees.get(lot.musee), lue = await lire(lot.adresse, lot.empreinte);
  return (m.liste ? lue[m.liste] : lue).map((f) => oeuvre(f, m, ranger)).filter(Boolean);
};

function compter(lot, sens) {
  recues += sens * lot.n;
  ajouter(comptes.musees, lot.musee, sens * lot.n);
  for (let i = 0; i < lot.n; i++) {
    ajouter(comptes.categories, lot.categories[lot.c[i]], sens);
    if (lot.y[i]) ajouter(comptes.siecles, siecle(lot.y[i]), sens);
    const a = artistes[lot.a[i]];
    if (a) {
      const avant = a.n;
      a.n += sens;
      nArtistes += (a.n > 0) - (avant > 0);
    }
  }
  for (const nom of ["themes", "techniques"]) for (const [t, liste] of lot[nom]) ajouter(comptes[nom], t, sens * liste.length);
}

function rangArtiste(nom) {
  const cle = cleArtiste(nom, sections.alias);
  if (!rangs.has(cle)) { rangs.set(cle, artistes.length); artistes.push({ cle, nom, n: 0 }); }
  return rangs.get(cle);
}

/** Pour chaque thème (ou technique), le rang de ses œuvres dans le morceau. */
function parSection(oeuvres, trouver) {
  const listes = new Map();
  oeuvres.forEach((o, i) => { for (const t of trouver(o)) if (listes.has(t)) listes.get(t).push(i); else listes.set(t, [i]); });
  return new Map([...listes].map(([t, l]) => [t, Uint32Array.from(l)]));
}

function garder(lot, oeuvres) {
  lot.n = oeuvres.length;
  lot.y = Int32Array.from(oeuvres, (o) => o.annee ?? 0);
  lot.categories = [...new Set(oeuvres.map((o) => o.categorie))];
  lot.c = Uint8Array.from(oeuvres, (o) => lot.categories.indexOf(o.categorie));
  lot.a = Int32Array.from(oeuvres, (o) => (o.artiste === INCONNU ? -1 : rangArtiste(o.artiste)));
  lot.themes = parSection(oeuvres, tables.themes);
  lot.techniques = parSection(oeuvres, tables.techniques);
  // Une ligne par œuvre : « titre artiste », sans accents ni majuscules.
  lot.texte = oeuvres.map((o) => plier(`${o.titre} ${o.artiste}`).replace(/\s+/g, " ")).join("\n");
  compter(lot, 1);
}

let annonce = null;
function annoncer(tout) {
  if (annonce && !tout) return;
  const envoyer = () => {
    annonce = null;
    postMessage({ type: "etat", recues, attendues: [...etats.values()].reduce((s, e) => s + e.oeuvres, 0), enCours: actifs + file.length > 0,
      pause, dernier, musees: Object.fromEntries(comptes.musees), categories: Object.fromEntries(comptes.categories),
      siecles: Object.fromEntries(comptes.siecles), nArtistes,
      themes: Object.fromEntries([...comptes.themes].map(([i, n]) => [sections.themes[i].cle, n])),
      techniques: Object.fromEntries([...comptes.techniques].map(([i, n]) => [sections.techniques[i].cle, n])) });
  };
  clearTimeout(annonce);
  if (tout) envoyer();
  else annonce = setTimeout(envoyer, 400);
}

function avancer() {
  while (!pause && actifs < ENSEMBLE && file.length) {
    const lot = file.shift();
    actifs++;
    libres(lot).then((oeuvres) => {
      // Entre-temps, la liste a pu changer.
      if (lots.get(lot.adresse) !== lot) return;
      garder(lot, oeuvres);
      dernier = { musee: lot.musee, n: lot.n, exemples: oeuvres.filter((o) => o.titre).slice(0, 1) };
    }).catch(() => { lot.perdu = true; }).finally(() => { actifs--; annoncer(!file.length && !actifs); avancer(); });
  }
}

/** Ce qui a changé depuis la dernière fois : au premier passage, tout. */
async function verifier() {
  const nouveaux = await lireEtats(plan);
  const file2 = [];
  for (const [cle, e] of nouveaux) {
    const m = musees.get(cle), voulus = morceaux(m, e.oeuvres);
    for (const lot of lots.values()) {
      if (lot.musee === cle && (lot.empreinte !== e.contenu || !voulus.includes(lot.adresse))) {
        if (lot.n !== undefined) compter(lot, -1);
        lots.delete(lot.adresse);
      }
    }
    voulus.forEach((adresse, rang) => {
      if (lots.has(adresse) && !lots.get(adresse).perdu) return;
      const lot = { adresse, musee: cle, empreinte: e.contenu, rang };
      lots.set(adresse, lot);
      file2.push(lot);
    });
  }
  // Une liste qui n'a pas répondu cette fois garde ce qu'on en savait.
  etats = new Map([...etats, ...nouveaux]);
  // Le début de chaque musée d'abord, les plus grands en tête : la page se remplit de tout à la fois.
  file2.sort((a, b) => a.rang - b.rang || etats.get(b.musee).oeuvres - etats.get(a.musee).oeuvres);
  file = file2;
  depuis = Date.now();
  annoncer(true);
  avancer();
  oublier();
}

/** Les listes remplacées quittent le cache. */
async function oublier() {
  const cache = await ouvrir(), bonnes = new Set([...lots.values()].map((l) => `${l.adresse}?contenu=${l.empreinte}`));
  for (const r of (await cache?.keys().catch(() => [])) ?? []) if (!bonnes.has(r.url)) cache.delete(r);
}

// ─── Chercher ───────────────────────────────────────────────────────────

/** Le rang des œuvres d'un morceau qui répondent à la vue, dans l'ordre. */
function* trouver(lot, vue) {
  if (vue.musee && lot.musee !== vue.musee) return;
  for (const nom of ["themes", "techniques"]) {
    if (vue[nom] !== undefined) { yield* lot[nom].get(vue[nom]) ?? []; return; }
  }
  if (vue.artiste !== undefined) {
    for (let i = 0; i < lot.n; i++) if (lot.a[i] === vue.artiste) yield i;
    return;
  }
  const c = vue.categorie ? lot.categories.indexOf(vue.categorie) : -1;
  if (vue.categorie && c < 0) return;
  const convient = (i) => (c < 0 || lot.c[i] === c) && (vue.siecle == null || (lot.y[i] && siecle(lot.y[i]) === vue.siecle));
  if (!vue.mots?.length) {
    for (let i = 0; i < lot.n; i++) if (convient(i)) yield i;
    return;
  }
  // Le mot le plus long d'abord, dans tout le texte ; les autres, sur la ligne trouvée.
  let ligne = 0, vu = 0, p = lot.texte.indexOf(vue.mots[0]);
  while (p >= 0) {
    for (let q = lot.texte.indexOf("\n", vu); q >= 0 && q < p; q = lot.texte.indexOf("\n", vu)) { ligne++; vu = q + 1; }
    const fin = lot.texte.indexOf("\n", p), bout = fin < 0 ? lot.texte.length : fin;
    const t = lot.texte.slice(vu, bout);
    if (convient(ligne) && vue.mots.every((m) => t.includes(m))) yield ligne;
    if (fin < 0) return;
    p = lot.texte.indexOf(vue.mots[0], fin);
  }
}

const mots = (texte) => plier(texte ?? "").split(/\s+/).filter(Boolean).sort((a, b) => b.length - a.length);

/** `n` œuvres de la vue après les `apres` premières, et combien il y en a dans ce qui est déjà reçu. */
async function montrer({ vue, apres = 0, n = 60 }) {
  vue = { ...vue, mots: mots(vue.texte) };
  if (vue.theme) vue.themes = sections.themes.findIndex((t) => t.cle === vue.theme);
  if (vue.technique) vue.techniques = sections.techniques.findIndex((t) => t.cle === vue.technique);
  if (vue.artiste) vue.artiste = rangs.get(cleArtiste(vue.artiste, sections.alias)) ?? null;
  let total = 0;
  const choisies = [];
  for (const lot of lots.values()) {
    if (lot.n === undefined) continue;
    const rangs = [];
    for (const i of trouver(lot, vue)) {
      if (total >= apres && total < apres + n) rangs.push(i);
      total++;
    }
    if (rangs.length) choisies.push([lot, rangs]);
  }
  const oeuvres = (await Promise.all(choisies.map(async ([lot, rangs]) => {
    const toutes = await libres(lot).catch(() => []);
    return rangs.map((i) => toutes[i]).filter(Boolean);
  }))).flat();
  return { oeuvres, total };
}

/** Les artistes dont le nom contient `texte`, les plus représentés d'abord. */
function chercherArtistes({ texte = "", n = 60 }) {
  const m = mots(texte);
  const trouves = artistes.filter((a) => a.n > 0 && m.every((x) => a.cle.includes(x) || plier(a.nom).includes(x)));
  return { total: trouves.length, artistes: trouves.sort((a, b) => b.n - a.n).slice(0, n).map(({ nom, n }) => ({ nom, n })) };
}

/** Quelques œuvres par musée, d'autres à chaque ouverture, pour les cartes et l'accueil de la page. */
async function vitrine({ parMusee = 3, cles }) {
  const resultat = {};
  await Promise.all(cles.map(async (cle) => {
    const lot = [...lots.values()].filter((l) => l.musee === cle && l.n).sort(() => Math.random() - 0.5)[0];
    if (!lot) return;
    const toutes = await libres(lot).catch(() => []);
    resultat[cle] = Array.from({ length: Math.min(parMusee, toutes.length) }, (_, k) => toutes[Math.floor((k + Math.random()) * toutes.length / Math.max(parMusee, 1))]);
  }));
  return resultat;
}

onmessage = async ({ data }) => {
  const { demande, numero } = data;
  try {
    if (demande === "commencer") {
      [plan, sections] = await Promise.all([lirePlan(), lireSections()]);
      tables = sectionneur(sections);
      ranger = classeur(plan.regles);
      musees = new Map(plan.musees.map((m) => [m.cle, m]));
      postMessage({ type: "musees", musees: plan.musees.map(({ cle, nom, ville, couleur, site, licence }) => ({ cle, nom, ville, couleur, site, licence })),
        themes: sections.themes.map(({ m, ...noms }) => noms), techniques: sections.techniques.map(({ mots, sauf, categories, ...noms }) => noms) });
      await verifier();
    } else if (demande === "verifier") {
      if (Date.now() - depuis > 60_000 && !file.length) await verifier(); else annoncer(true);
    } else if (demande === "pause") {
      pause = data.pause;
      annoncer(true);
      avancer();
    } else {
      postMessage({ type: "reponse", numero, reponse: await { montrer, vitrine, chercherArtistes }[demande](data) });
    }
  } catch (e) {
    postMessage(numero ? { type: "reponse", numero, erreur: String(e) } : { type: "panne", erreur: String(e) });
  }
};
