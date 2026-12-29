// La page « Collections du monde, en direct » : les œuvres arrivent des listes des musées (ouvrier.js) et
// la page se remplit sous les yeux, comme l'application iPhone. Les vues sont dans l'adresse :
// #/musee/louvre, #/artiste/Claude%20Monet, #/theme/nuit, #/technique/pastel, #/categorie/Peinture,
// #/siecle/19, #/cherche/van%20gogh.

import { poser } from "./images.js";
import { completer, INCONNU, lirePlan } from "./listes.js";

const racine = document.getElementById("collections");
const textes = JSON.parse(racine.dataset.textes), langue = document.documentElement.lang;
const nombre = (n) => n.toLocaleString(langue);
const dire = (cle, ...v) => v.reduce((t, x) => t.replace("#", () => x), textes[cle]);
const $ = (s) => racine.querySelector(s);
/** Un élément : el("a", { class: "chip", href }, "texte", enfant…). */
function el(nom, attributs = {}, ...enfants) {
  const e = document.createElement(nom);
  for (const [k, v] of Object.entries(attributs)) if (k.startsWith("on")) e.addEventListener(k.slice(2), v); else if (v != null) e.setAttribute(k, v);
  e.append(...enfants.filter((x) => x != null));
  return e;
}

// ─── L'ouvrier ──────────────────────────────────────────────────────────

const ouvrier = new Worker(new URL("ouvrier.js", import.meta.url), { type: "module" });
const attentes = new Map();
let numero = 0;
const demander = (demande, reste) => new Promise((ok, non) => {
  attentes.set(++numero, [ok, non]);
  ouvrier.postMessage({ demande, numero, ...reste });
});

// ─── Les noms, dans la langue de la page ────────────────────────────────

const romain = (n) => [["C", 100], ["XC", 90], ["L", 50], ["XL", 40], ["X", 10], ["IX", 9], ["V", 5], ["IV", 4], ["I", 1]].reduce((t, [l, v]) => { while (n >= v) { t += l; n -= v; } return t; }, "");
const SIECLES = {
  fr: (n) => `${romain(n)}${n === 1 ? "ᵉʳ" : "ᵉ"} siècle`, es: (n) => `siglo ${romain(n)}`, it: (n) => `${romain(n)} secolo`, pt: (n) => `século ${romain(n)}`,
  de: (n) => `${n}. Jahrhundert`, en: (n) => `${n}${n % 10 === 1 && n !== 11 ? "st" : n % 10 === 2 && n !== 12 ? "nd" : n % 10 === 3 && n !== 13 ? "rd" : "th"} century`,
};
const AVANT = { fr: "av. J.-C.", en: "BC", es: "a. C.", de: "v. Chr.", it: "a.C.", pt: "a.C." };
const nomSiecle = (s) => (s === -999 ? textes.prehistoire : s < 0 ? `${SIECLES[langue](-s)} ${AVANT[langue]}` : SIECLES[langue](s));
const nomCategorie = (c) => textes.categories[c] ?? c;
const nomArtiste = (a) => (a === INCONNU ? textes.inconnu : a);

/** « Londres, Royaume-Uni » : les pays sont écrits en français dans la liste. */
let pays = null;
function nomVille(ville) {
  if (langue === "fr") return ville;
  if (!pays) {
    const fr = new Intl.DisplayNames("fr", { type: "region" }), ici = new Intl.DisplayNames(langue, { type: "region" });
    pays = new Map();
    for (let i = 65; i <= 90; i++) for (let j = 65; j <= 90; j++) {
      const code = String.fromCharCode(i, j);
      try { const nom = fr.of(code); if (nom !== code) pays.set(nom, ici.of(code)); } catch { /* pas un pays */ }
    }
  }
  const [v, p] = ville.split(", ");
  return p ? `${v}, ${pays.get(p) ?? p}` : v;
}

// ─── Le bandeau ─────────────────────────────────────────────────────────

let musees = new Map(), etat = null, plan = null;
const noms = { theme: new Map(), technique: new Map() };

function bandeau() {
  const b = $(".direct"), attend = Math.max(etat.attendues, etat.recues);
  b.dataset.etat = etat.pause ? "pause" : etat.enCours ? "cherche" : "direct";
  $(".direct-texte").textContent = etat.enCours && !etat.pause ? dire("arrivent", nombre(etat.recues)) : dire(etat.pause ? "pause" : "ajour", nombre(etat.recues));
  $(".direct-detail").textContent = etat.enCours && etat.dernier ? `${musees.get(etat.dernier.musee)?.nom} · +${nombre(etat.dernier.n)}` : dire("musees", nombre(Object.values(etat.musees).filter(Boolean).length));
  const barre = $("progress");
  barre.max = attend || 1;
  barre.value = etat.recues;
  barre.hidden = !etat.enCours;
  const bouton = $(".direct-pause");
  bouton.hidden = !etat.enCours && !etat.pause;
  bouton.textContent = textes[etat.pause ? "reprendre" : "suspendre"];
}

// ─── Les vues ───────────────────────────────────────────────────────────

function lireVue() {
  const [, type, brute] = /^#\/(musee|artiste|theme|technique|categorie|siecle|cherche)\/(.+)$/.exec(location.hash) ?? [];
  if (!type) return null;
  const valeur = decodeURIComponent(brute);
  return type === "siecle" ? { siecle: Number(valeur) } : type === "cherche" ? { texte: valeur } : { [type]: valeur };
}
const adresse = (type, valeur) => `#/${type}/${encodeURIComponent(valeur)}`;
const majuscule = (t) => t.charAt(0).toUpperCase() + t.slice(1);
const titreDe = (vue) => (vue.musee ? musees.get(vue.musee)?.nom ?? vue.musee : vue.artiste ? vue.artiste
  : vue.theme || vue.technique ? majuscule(noms[vue.theme ? "theme" : "technique"].get(vue.theme ?? vue.technique) ?? "") : vue.categorie ? nomCategorie(vue.categorie)
  : vue.siecle != null ? nomSiecle(vue.siecle) : dire("recherche", nomArtiste(vue.texte)));

const images = new IntersectionObserver((vues) => {
  for (const { target, isIntersecting } of vues) if (isIntersecting) { images.unobserve(target); target.dispatchEvent(new Event("voir")); }
}, { rootMargin: "400px" });

function carte(o) {
  const image = el("img", { alt: "", decoding: "async", referrerpolicy: "no-referrer" });
  poser(image, o.vignette);
  const c = el("button", { class: "monde-direct-carte", type: "button", onclick: () => ouvrirFiche(o) }, image,
    el("strong", {}, o.titre || textes.sansTitre), el("span", {}, [nomArtiste(o.artiste), o.date].filter(Boolean).join(", ")));
  // Un musée qui ne prête pas cette image : l'œuvre s'efface plutôt que de laisser un trou.
  image.addEventListener("perdue", () => { c.hidden = true; });
  return c;
}

const montrables = new Map();
let vue = null, montrees = 0, total = 0, charge = null, rendue = 0;

/** La suite de la grille ; `neuf` : depuis le début. */
async function suite(neuf) {
  if (charge && !neuf) return charge;
  const rendu = neuf ? ++rendue : rendue, grille = $(".monde-direct-grille");
  if (neuf) montrees = 0;
  charge = demander("montrer", { vue, apres: montrees, n: 60 }).then((r) => {
    if (rendu !== rendue) return;
    // Les cartes déjà là restent les mêmes : rien ne clignote quand des œuvres s'ajoutent.
    const neuves = r.oeuvres.map((o) => {
      const cle = `${o.musee}/${o.id}`;
      if (!montrables.has(cle)) montrables.set(cle, carte(o));
      return montrables.get(cle);
    });
    if (neuf) grille.replaceChildren(...neuves); else grille.append(...neuves);
    montrees += r.oeuvres.length;
    total = r.total;
    compteVue();
  }).finally(() => { if (rendu === rendue) charge = null; });
  return charge;
}

function compteVue() {
  $(".monde-direct-compte").textContent = total ? dire("oeuvres", nombre(total)) + (etat?.enCours ? ` · ${textes.encore}` : "") : etat?.enCours ? textes.encore : textes.rien;
  $(".monde-direct-suite").hidden = montrees >= total;
}

function afficher() {
  vue = lireVue();
  const accueil = !vue;
  $(".monde-direct-accueil").hidden = !accueil;
  $(".monde-direct-vue").hidden = accueil;
  const champ = $("input[type=search]");
  if (document.activeElement !== champ) champ.value = vue?.texte ?? "";
  if (accueil) return tableaux();
  const m = vue.musee && musees.get(vue.musee);
  $(".monde-direct-titre").textContent = titreDe(vue);
  $(".monde-direct-lieu").replaceChildren(...(m ? [nomVille(m.ville), " · ", el("a", { href: m.site, rel: "noopener", target: "_blank" }, new URL(m.site).host)] : []));
  $(".monde-direct-grille").replaceChildren();
  // Une recherche montre aussi les artistes de ce nom.
  const trouves = $(".monde-direct-trouves"), cherchee = vue.texte;
  trouves.replaceChildren();
  if (cherchee) demander("chercherArtistes", { texte: cherchee, n: 8 }).then((r) => {
    if (vue?.texte === cherchee) trouves.replaceChildren(...r.artistes.map((a) => el("a", { class: "chip", href: adresse("artiste", a.nom) }, `${a.nom} `, el("span", {}, nombre(a.n)))));
  });
  montrables.clear();
  $(".monde-direct-compte").textContent = "";
  total = 0;
  suite(true);
}

/** Les chiffres des catégories, des siècles et des musées montent tout seuls : on ne refait que ce qui change. */
const puces = new Map();
function puce(conteneur, type, valeur, nom, n, ordre) {
  const cle = `${type}/${valeur}`;
  let p = puces.get(cle);
  if (!p) {
    p = el("a", { class: "chip", href: adresse(type, valeur) }, `${nom} `, el("span"));
    puces.set(cle, p);
    conteneur.append(p);
  }
  p.lastChild.textContent = nombre(n);
  p.style.order = ordre;
  p.hidden = !n;
  return p;
}

/** Une section dont on ne montre que le début, tant qu'on ne demande pas le reste. */
const MONTREES = 40;
const ouvertes = new Set();
function section(type, liste) {
  const conteneur = $(`.monde-direct-${type}s`), rangees = liste.filter(([, , n]) => n > 0).sort((a, b) => b[2] - a[2]);
  const tout = ouvertes.has(type) || rangees.length <= MONTREES + 5, vues = tout ? rangees : rangees.slice(0, MONTREES);
  const gardees = new Set(vues.map(([valeur, nom, n], i) => puce(conteneur, type, valeur, nom, n, i)));
  for (const p of conteneur.querySelectorAll("a")) p.hidden = !gardees.has(p);
  let bouton = conteneur.querySelector("button");
  bouton ??= conteneur.appendChild(el("button", { class: "chip", type: "button", onclick: () => { ouvertes.add(type); tableaux(); } }));
  bouton.textContent = dire("tout", nombre(rangees.length));
  bouton.style.order = 1e6;
  bouton.hidden = tout;
}

let artistesLe = 0;
async function artistes() {
  if (Date.now() - artistesLe < 2500 && etat.enCours) return;
  artistesLe = Date.now();
  $(".monde-direct-n-artistes").textContent = nombre(etat.nArtistes);
  const { artistes: liste } = await demander("chercherArtistes", { n: ouvertes.has("artiste") ? 1000 : MONTREES });
  const conteneur = $(".monde-direct-artistes");
  const gardes = new Set(liste.map((a, i) => puce(conteneur, "artiste", a.nom, a.nom, a.n, i)));
  for (const p of conteneur.querySelectorAll("a")) p.hidden = !gardes.has(p);
  let bouton = conteneur.querySelector("button");
  bouton ??= conteneur.appendChild(el("button", { class: "chip", type: "button", onclick: () => { ouvertes.add("artiste"); artistesLe = 0; artistes(); } }, textes.plus));
  bouton.style.order = 1e6;
  bouton.hidden = ouvertes.has("artiste") || liste.length < MONTREES;
}

const cartes = new Map();
function tableaux() {
  if (!etat) return;
  for (const type of ["theme", "technique"]) section(type, Object.entries(etat[`${type}s`]).map(([cle, n]) => [cle, noms[type].get(cle) ?? cle, n]));
  artistes();
  for (const [c, n] of Object.entries(etat.categories)) puce($(".monde-direct-categories"), "categorie", c, nomCategorie(c), n, -n);
  for (const [s, n] of Object.entries(etat.siecles)) puce($(".monde-direct-siecles"), "siecle", s, nomSiecle(Number(s)), n, Number(s));
  for (const [cle, m] of musees) {
    const n = etat.musees[cle] ?? 0;
    let c = cartes.get(cle);
    if (!c && n) {
      const vitrine = el("div", { class: "monde-direct-vitrine" });
      c = el("a", { class: "monde-direct-musee", href: adresse("musee", cle), style: `--musee:${m.couleur}` }, vitrine, el("strong", {}, m.nom), el("span", {}, nomVille(m.ville)), el("em"));
      c.addEventListener("voir", async () => {
        const o = (await demander("vitrine", { cles: [cle] }).catch(() => ({})))[cle] ?? [];
        vitrine.replaceChildren(...o.map((x) => {
          const image = el("img", { alt: "", referrerpolicy: "no-referrer" });
          poser(image, x.vignette);
          return image;
        }));
      });
      cartes.set(cle, c);
      $(".monde-direct-musees").append(c);
      images.observe(c);
    }
    if (c) { c.lastChild.textContent = dire("oeuvres", nombre(n)); c.style.order = -n; c.hidden = !n; }
  }
}

// ─── La fiche d'une œuvre ───────────────────────────────────────────────

async function ouvrirFiche(o) {
  const d = document.getElementById("monde-direct-fiche"), m = musees.get(o.musee);
  const image = el("img", { src: o.vignette, alt: o.titre, referrerpolicy: "no-referrer" });
  const plus = el("div"), lien = el("a", { class: "button", href: o.page, rel: "noopener", target: "_blank" }, dire("chez", m.nom));
  const remplir = (x) => {
    plus.replaceChildren(...[x.technique, x.mesures, x.origine].filter(Boolean).map((t) => el("p", {}, t)), ...(x.texte ? [el("p", { class: "monde-direct-texte" }, x.texte)] : []));
    lien.href = x.page;
    if (!x.grande || x.grande === image.src) return;
    const grande = new Image();
    grande.referrerPolicy = "no-referrer";
    grande.onload = () => { image.src = grande.src; };
    grande.src = x.grande;
  };
  remplir(o);
  d.replaceChildren(el("button", { class: "monde-direct-fermer", type: "button", "aria-label": textes.fermer, onclick: () => d.close() }, "✕"), image,
    el("div", { class: "monde-direct-cartel" }, el("h2", {}, o.titre || textes.sansTitre),
      el("p", {}, el(o.artiste === INCONNU ? "span" : "a", { href: adresse("artiste", o.artiste), onclick: () => d.close() }, nomArtiste(o.artiste)), o.date ? `, ${o.date}` : ""),
      plus, el("p", { class: "muted" }, `${m.nom}, ${nomVille(m.ville)}`), lien, el("p", { class: "muted" }, langue === "fr" ? m.licence : textes.libre)));
  d.showModal();
  plan ??= lirePlan();
  const complete = await completer(o, (await plan).musees.find((x) => x.cle === o.musee)).catch(() => o);
  if (d.open && d.contains(image)) remplir(complete);
}

// ─── Tout mettre en marche ──────────────────────────────────────────────

let dernierRendu = 0;
ouvrier.onmessage = ({ data }) => {
  if (data.type === "reponse") {
    const [ok, non] = attentes.get(data.numero) ?? [];
    attentes.delete(data.numero);
    data.erreur ? non?.(new Error(data.erreur)) : ok?.(data.reponse);
  } else if (data.type === "musees") {
    musees = new Map(data.musees.map((m) => [m.cle, m]));
    noms.theme = new Map(data.themes.map((t) => [t.cle, t[langue]]));
    noms.technique = new Map(data.techniques.map((t) => [t.cle, t[langue]]));
    if (lireVue()) afficher();
  } else if (data.type === "panne") {
    $(".direct").dataset.etat = "horsligne";
    $(".direct-texte").textContent = textes.horsligne;
    $(".direct-detail").textContent = "";
  } else if (data.type === "etat") {
    etat = data;
    bandeau();
    // L'accueil montre les mêmes chiffres (accueil.js).
    if (!etat.enCours && !etat.pause) {
      try { localStorage.setItem("arteon-chiffres", JSON.stringify({ oeuvres: etat.recues, artistes: etat.nArtistes, attendues: etat.attendues })); } catch { /* navigation privée */ }
    }
    if (!vue) return tableaux();
    // Une grille presque vide se remplit à mesure ; une grille pleine ne bouge pas sous les yeux, seul son compte monte.
    if (montrees < 60) suite(true);
    else if (Date.now() - dernierRendu > 2000 || !etat.enCours) {
      dernierRendu = Date.now();
      demander("montrer", { vue, apres: 0, n: 0 }).then((r) => { total = r.total; compteVue(); });
    }
  }
};
ouvrier.onerror = () => ouvrier.onmessage({ data: { type: "panne" } });
ouvrier.postMessage({ demande: "commencer" });

let saisie;
$("input[type=search]").addEventListener("input", (e) => {
  clearTimeout(saisie);
  saisie = setTimeout(() => {
    const texte = e.target.value.trim();
    history.replaceState(null, "", texte ? adresse("cherche", texte) : "#");
    afficher();
  }, 250);
});
$("form").addEventListener("submit", (e) => e.preventDefault());
$(".direct-pause").addEventListener("click", () => ouvrier.postMessage({ demande: "pause", pause: !etat?.pause }));
$(".monde-direct-retour").addEventListener("click", (e) => { e.preventDefault(); history.pushState(null, "", "#"); afficher(); });
new IntersectionObserver(([v]) => { if (v.isIntersecting && vue && montrees < total) suite(); }, { rootMargin: "900px" }).observe($(".monde-direct-suite"));
addEventListener("hashchange", () => {
  afficher();
  (vue ? $(".monde-direct-vue") : racine).scrollIntoView();
});
// Les listes sont refaites pendant qu'on regarde : on y retourne toutes les cinq minutes, et au retour sur la page.
const verifier = () => { if (!document.hidden) ouvrier.postMessage({ demande: "verifier" }); };
setInterval(verifier, 5 * 60_000);
document.addEventListener("visibilitychange", verifier);
addEventListener("online", () => ouvrier.postMessage({ demande: etat ? "verifier" : "commencer" }));
afficher();
