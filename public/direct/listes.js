// Les listes d'œuvres des musées, lues en direct comme le fait l'application iPhone
// (ios/ARTEON.swiftpm/Harvest.swift) : chaque musée est décrit dans moisson.json, et ses listes, refaites
// par GitHub, sont dans la branche « listes ». Rien ne passe par un serveur d'ARTEON.

import { vignetteDirecte } from "./commons.js";

const DEPOT = "https://raw.githubusercontent.com/maxlestage/ARTEON/";
const DERNIERE_ANNEE = 1930, DERNIERE_MORT = 1955;
export const AUTRES = "Autres objets", INCONNU = "Artiste inconnu";

const lire = async (adresse, options) => {
  const r = await fetch(adresse, options);
  if (!r.ok) throw new Error(`${r.status} ${adresse}`);
  return r.json();
};

/** Les musées et les règles : ceux du site, puis ceux du dépôt s'ils sont plus récents (un musée ajouté
 * apparaît donc sans refaire le site). */
export async function lirePlan() {
  const [ici, depot] = await Promise.all([
    lire(new URL("moisson.json", import.meta.url), { cache: "no-cache" }).catch(() => null),
    lire(`${DEPOT}master/outils/monde/moisson.json`, { cache: "no-cache" }).catch(() => null),
  ]);
  if (!ici && !depot) throw new Error("moisson.json");
  const musees = new Map([...(ici?.musees ?? []), ...(depot?.format > 1 ? [] : depot?.musees ?? [])].map((m) => [m.cle, m]));
  return { musees: [...musees.values()].filter((m) => m.etat && m.lots?.length === 1), regles: ici ?? {} };
}

/** Les thèmes, les techniques et les autres noms des artistes (outils/direct.py). */
export async function lireSections() {
  const [sections, alias] = await Promise.all(["sections.json", "alias.json"].map((f) => lire(new URL(f, import.meta.url), { cache: "no-cache" }).catch(() => null)));
  return { themes: sections?.themes ?? [], techniques: sections?.techniques ?? [], alias: alias ?? {} };
}

/** Ce que disent les listes d'elles-mêmes : pour chaque musée, son nombre d'œuvres, sa date et l'empreinte
 * de son contenu. */
export async function lireEtats(plan) {
  const adresses = [...new Set(plan.musees.map((m) => m.etat))];
  const insister = async (a, essai = 0) => {
    try { return await lire(a, { cache: "no-cache" }); } catch {
      if (essai === 2) return null;
      await new Promise((ok) => setTimeout(ok, 1200 * (essai + 1)));
      return insister(a, essai + 1);
    }
  };
  const lus = await Promise.all(adresses.map((a) => insister(a)));
  if (lus.every((e) => !e)) throw new Error("etat.json");
  const etats = Object.assign({}, ...lus.filter(Boolean));
  return new Map(plan.musees.filter((m) => etats[m.cle]?.oeuvres > 0).map((m) => [m.cle, etats[m.cle]]));
}

// ─── Une fiche ──────────────────────────────────────────────────────────

const chemin = (v, c) => c.split(".").reduce((x, k) => (x == null ? null : x[k]), v);
const enTexte = (v) => (v == null || typeof v === "object" ? "" : String(v));

/** « a.0.b » ; « a|b », b si a est vide ; « a+b », les deux. */
function valeur(fiche, champ) {
  for (const choix of champ.split("|")) {
    const texte = choix.split("+").map((c) => enTexte(chemin(fiche, c))).filter(Boolean).join(" ");
    if (texte) return texte;
  }
  return "";
}

const annees = (t) => [...t.matchAll(/(?<!\d)(\d{4})(?!\d)/g)].map((m) => Number(m[1])).filter((a) => a >= 1000 && a <= 2100);

/** Une année : un nombre (négatif avant notre ère), une date, ou ce que dit le cartel. */
export function annee(texte) {
  if (!texte) return null;
  if (/^-?\d+$/.test(texte)) {
    const n = Number(texte);
    return n && n < 2100 ? n : null;
  }
  const a = annees(texte)[0];
  if (a) return a;
  const avant = /(\d{1,5})\s*(?:B\.?\s?C|av\.)/i.exec(texte);
  if (avant) return -Number(avant[1]);
  const siecle = /(\d{1,2})(?:st|nd|rd|th|e|ᵉ)\s+(?:century|siècle)/i.exec(texte);
  return siecle ? (Number(siecle[1]) - 1) * 100 + 1 : null;
}

function vie(texte) {
  const a = annees(texte);
  if (a.length === 1) return /born|[–-]\s*$/.test(texte) ? [a[0], null] : [null, a[0]];
  return [a[0] ?? null, a[1] ?? null];
}

/** Libre en Europe comme aux États-Unis : artiste mort en 1955 ou avant, œuvre d'avant 1931. */
function libre(date, fin, mort, ne) {
  if ([...annees(date), ...(fin != null ? [fin] : [])].some((a) => a > DERNIERE_ANNEE)) return false;
  if (mort != null) return mort <= DERNIERE_MORT;
  return ne == null || ne <= 1890;
}

const SIGNES = { "&amp;": "&", "&quot;": '"', "&#39;": "'", "&apos;": "'", "&nbsp;": " ", "&lt;": "<", "&gt;": ">" };
const sansBalises = (t) => (/[<&]/.test(t)
  ? t.replace(/<\/?[a-z][^>]*>/gi, "").replace(/&(?:amp|quot|#39|apos|nbsp|lt|gt);/g, (s) => SIGNES[s]).replace(/\s+/g, " ").trim() : t);

/** « Goya, Francisco, 1746-1828. » → « Francisco Goya ». */
function ordonner(nom) {
  const parts = nom.split(", "), garde = parts.slice(0, (parts.findIndex((p) => /\d/.test(p)) + 1 || parts.length + 1) - 1);
  if (!garde[0]) return nom;
  const net = (t) => (/\S{2,}\.$/.test(t) && t.split(" ").pop().length > 2 ? t.slice(0, -1) : t);
  return garde.length > 1 ? [net(garde[1]), garde[0], ...garde.slice(2).map(net)].join(" ") : net(garde[0]);
}

/** « Unidentified artist, Italy » n'est pas un artiste : ce qu'il dit d'autre, ou `null` si c'est un nom. */
function anonyme(nom) {
  const m = /^(?:(?:artist|maker|illuminator|kunstner)\s+)?(?:unknown|unidentified|anonymous|ubekendt)\b[ ,()]*(?:(?:artist|maker|illuminator|kunstner)\b)?[ ,()]*(.*?)[ ,()]*$/i.exec(nom);
  if (!m || /^master\b/i.test(m[1])) return null;
  return /\d|KKS/.test(m[1]) ? "" : m[1];
}

const remplir = (modele, v) => String(modele ?? "").replace(/\{(\w+)\}/g, (tout, k) => v[k] ?? tout);
const echanger = (adresse, textes) => {
  for (let i = 0; i + 1 < (textes?.length ?? 0); i += 2) adresse = adresse.replaceAll(textes[i], textes[i + 1]);
  return adresse;
};

/** Les règles de rangement (outils/categories.py). */
export function classeur(regles) {
  const larges = (regles.categories ?? []).map(([nom, motif]) => [nom, new RegExp(motif)]);
  const motif = (m) => (m ? new RegExp(m) : null);
  const fines = (regles.affinage ?? []).map(([nom, de, titre, technique, origine]) => ({ nom, de: new Set(de), titre: motif(titre), technique: motif(technique), origine: motif(origine) }));
  const deja = new Map();
  const large = (texte) => {
    if (!texte) return null;
    if (!deja.has(texte)) {
      if (deja.size > 20000) deja.clear();
      deja.set(texte, larges.find(([, r]) => r.test(texte))?.[0] ?? null);
    }
    return deja.get(texte);
  };
  return (type, technique, titre, origine) => {
    [type, technique, titre, origine] = [type, technique, titre, origine].map((t) => t.toLowerCase().trim());
    const base = large(type) ?? large(technique) ?? AUTRES;
    const plus = fines.find((r) => r.de.has(base) && !(r.origine && !r.origine.test(origine))
      && ((r.titre && titre && r.titre.test(titre)) || (r.technique && technique && r.technique.test(technique))));
    return plus?.nom ?? base;
  };
}

/** L'œuvre d'une fiche de la liste du musée `m` ; `null` si elle n'est pas libre, ou sans image. */
export function oeuvre(fiche, m, ranger) {
  const v = {};
  for (const champ in m.champs) v[champ] = valeur(fiche, m.champs[champ]);
  if (!v.id || !(m.exige ?? []).every((c) => v[c] && v[c] !== "false")) return null;
  for (const c in m.egal ?? {}) if (v[c] !== m.egal[c]) return null;
  let artiste = sansBalises(v.artiste ?? "");
  if (m.artiste_jusqua) artiste = artiste.split(m.artiste_jusqua)[0];
  artiste = artiste.replace(/^[^\s:]+(?: [^\s:]+)?: (?=.)/, (role) => (/^[\p{L} ]+: $/u.test(role) ? "" : role));
  if (m.artiste_inverse) artiste = ordonner(artiste);
  const ailleurs = artiste ? anonyme(artiste) : null;
  if (ailleurs !== null) artiste = "";
  const origine = v.origine || ailleurs || "";
  let [ne, mort] = [annee(v.ne), annee(v.mort)];
  if (ne == null && mort == null && v.vie) [ne, mort] = vie(v.vie);
  const y = annee(v.annee) ?? annee(v.date), fin = annee(v.fin) ?? y;
  if (!libre(v.date ?? "", fin, mort, ne)) return null;
  const type = (v.type ?? "").toLowerCase();
  const connu = Object.entries(m.types ?? {}).filter(([k]) => type.includes(k)).map(([, t]) => t).join(" ");
  const titre = sansBalises(v.titre ?? "").slice(0, 200);
  return {
    id: v.id, titre, artiste: artiste || INCONNU, date: v.date?.startsWith("-") ? "" : v.date ?? "", annee: y,
    technique: (v.technique ?? "").slice(0, 200), origine: origine.slice(0, 80),
    categorie: ranger ? ranger(connu || `${type} ${v.classement ?? ""}`, v.technique ?? "", titre, origine) : AUTRES,
    vignette: vignetteDirecte(echanger(remplir(m.vignette, v), m.vignette_remplace)),
    grande: m.grande ? echanger(remplir(m.grande, v), m.grande_remplace) : null,
    page: m.lien ? remplir(m.lien, v) : m.site, musee: m.cle,
  };
}

/** Le détail d'une œuvre, demandé au musée quand on l'ouvre (s'il répond aux navigateurs). */
export async function completer(o, m) {
  if (!m.fiche) return o;
  const lue = await lire(m.fiche.adresse.replace("{id}", encodeURIComponent(o.id)), { signal: AbortSignal.timeout(8000) }).catch(() => null);
  if (!lue) return o;
  const fiche = m.fiche.racine ? chemin(lue, m.fiche.racine) : lue, v = {};
  for (const champ in m.fiche.champs) v[champ] = sansBalises(valeur(fiche, m.fiche.champs[champ]));
  const grande = remplir(m.fiche.grande, v);
  return { ...o, technique: v.technique || o.technique, mesures: v.mesures ?? "", texte: v.texte ?? "",
    grande: grande && !grande.includes("{") ? grande : o.grande, page: v.page || o.page };
}

// ─── Les sections ───────────────────────────────────────────────────────

const enMots = (texte) => plier(texte).split(/[^a-z0-9\u0080-\uffff]+/).filter(Boolean);

/** Des mots et des suites de mots (« still life », « ^or » : au début), cherchés tous à la fois. */
class Table {
  racine = new Map();
  ajouter(mots, valeur) {
    let noeud = this.racine;
    const suite = enMots(mots);
    if (mots.startsWith("^") && suite.length) suite[0] = `^${suite[0]}`;
    suite.forEach((m, i) => {
      if (!noeud.has(m)) noeud.set(m, { valeurs: [], suite: null });
      const n = noeud.get(m);
      if (i === suite.length - 1) { if (!n.valeurs.includes(valeur)) n.valeurs.push(valeur); } else noeud = n.suite ??= new Map();
    });
  }
  chercher(mots, trouve) {
    for (let i = 0; i < mots.length; i++) {
      for (const debut of i ? [mots[i]] : [mots[0], `^${mots[0]}`]) {
        let n = this.racine.get(debut);
        for (let j = i + 1; n; j++) {
          for (const v of n.valeurs) trouve.add(v);
          n = n.suite?.get(mots[j]);
        }
      }
    }
    return trouve;
  }
}

/** Range une œuvre dans les thèmes (son titre et son origine) et dans les techniques, comme l'application
 * (ios/ARTEON.swiftpm/Sections.swift). */
export function sectionneur({ themes, techniques }) {
  const parTheme = new Table(), oui = new Table(), non = new Table(), parCategorie = new Map(), deja = new Map();
  themes.forEach((t, i) => t.m.forEach((m) => parTheme.ajouter(m, i)));
  techniques.forEach((t, i) => {
    t.mots.forEach((m) => oui.ajouter(m, i));
    t.sauf.forEach((m) => non.ajouter(m, i));
    t.categories.forEach((c) => parCategorie.set(c, [...(parCategorie.get(c) ?? []), i]));
  });
  return {
    themes: (o) => parTheme.chercher(enMots(`${o.titre} ${o.origine}`), new Set()),
    techniques(o) {
      if (!o.technique) return parCategorie.get(o.categorie) ?? [];
      if (!deja.has(o.technique)) {
        if (deja.size > 20000) deja.clear();
        const mots = enMots(o.technique), trouve = oui.chercher(mots, new Set());
        if (trouve.size) for (const i of non.chercher(mots, new Set())) trouve.delete(i);
        deja.set(o.technique, [...trouve]);
      }
      return deja.get(o.technique);
    },
  };
}

/** La clé d'un artiste, la même que dans Explorer et l'application : « Rembrandt van Rijn » et
 * « Rembrandt » ne font qu'un. */
export function cleArtiste(nom, alias) {
  const m = /^(.+?)\s*\((.+)\)$/.exec(nom.trim());
  const n = m ? (plier(m[2]).includes(plier(m[1]).split(/\s+/)[0]) ? m[2] : m[1]) : nom;
  const cle = plier(n).replace(/[-‐–'’.,]/g, " ").replace(/\s+/g, " ").trim();
  return alias[cle] ?? cle;
}

/** Les adresses des morceaux de la liste d'un musée de `n` œuvres. */
export function morceaux(m, n) {
  const lot = m.lots[0], pas = m.par_page;
  if (!pas || !lot.includes("{offset}")) return [lot];
  return Array.from({ length: Math.ceil(n / pas) }, (_, k) => lot.replace("{offset}", k * pas));
}

export const plier = (t) => t.replace(/[œŒ]/g, "oe").replace(/[æÆ]/g, "ae").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();

/** Le siècle d'une année : 19, -5, ou -999 avant l'histoire. */
export const siecle = (y) => (y <= -10000 ? -999 : y < 0 ? -(Math.floor((-y - 1) / 100) + 1) : Math.floor((y - 1) / 100) + 1);
