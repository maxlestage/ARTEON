// L'accueil vivant. À chaque ouverture : d'autres tableaux dans les cadres et sur les cartes, des œuvres qui
// arrivent des musées sous les yeux, des chiffres qui montent. Les listes sont celles de l'application
// (listes.js) ; on n'en lit ici que quelques morceaux, pris au hasard.

import { secours } from "./commons.js";
import { INCONNU, lireEtats, lirePlan, morceaux, oeuvre } from "./listes.js";

const bloc = document.getElementById("direct"), base = new URL("..", import.meta.url).pathname;
const textes = JSON.parse(bloc.dataset.textes), langue = document.documentElement.lang, pages = `${base}${langue === "fr" ? "" : `${langue}/`}`;
const propres = Number(bloc.dataset.oeuvres);
const nombre = (n) => n.toLocaleString(langue);
const dire = (cle, ...v) => v.reduce((t, x) => t.replace("#", () => x), textes[cle]);
const calme = matchMedia("(prefers-reduced-motion: reduce)").matches;
const attendre = (ms) => new Promise((ok) => setTimeout(ok, ms));
const auHasard = (l) => l[Math.floor(Math.random() * l.length)];
function melanger(l) {
  l = [...l];
  for (let i = l.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1)); [l[i], l[j]] = [l[j], l[i]]; }
  return l;
}
const balise = (nom, classe, texte) => Object.assign(document.createElement(nom), { className: classe ?? "", textContent: texte ?? "" });

/** Une image entièrement reçue, ou `null` si elle ne vient pas. */
const recevoir = (src) => new Promise((ok) => {
  const image = new Image();
  image.referrerPolicy = "no-referrer";
  image.onload = () => ok(image.naturalWidth > 40 ? image : null);
  image.onerror = () => ok(null);
  image.src = src;
  setTimeout(() => ok(null), 12_000);
});
const charger = async (src) => await recevoir(src) ?? (secours(src) === src ? null : recevoir(secours(src)));

/** Trois images à la fois : un musée qu'on presse finit par refuser. */
async function chargerToutes(liste, faire) {
  const file = [...liste];
  await Promise.all([1, 2, 3].map(async () => { while (file.length) await faire(file.shift()); }));
}

// ─── Les chiffres ───────────────────────────────────────────────────────

const chiffres = Object.fromEntries([...document.querySelectorAll("[data-direct]")].map((e) => [e.dataset.direct, e]));
const montres = {}, vus = new Set();

/** Un chiffre monte jusqu'à sa nouvelle valeur, dès qu'on le voit. */
function compter(nom, but) {
  const e = chiffres[nom];
  e.dataset.but = but;
  if (vus.has(nom)) monter(nom);
}
function monter(nom) {
  const e = chiffres[nom], but = Number(e.dataset.but ?? e.dataset.valeur), de = montres[nom] ?? 0;
  if (de === but) return;
  montres[nom] = but;
  if (calme || document.hidden) { e.textContent = nombre(but); return; }
  const debut = performance.now(), duree = 1100 + 900 * Math.min(1, Math.log10(Math.abs(but - de) + 1) / 5);
  e.classList.add("monte");
  const pas = (t) => {
    const k = Math.min(1, (t - debut) / duree);
    if (montres[nom] !== but) return;
    e.textContent = nombre(Math.round(de + (but - de) * (1 - (1 - k) ** 4)));
    if (k < 1) requestAnimationFrame(pas); else e.classList.remove("monte");
  };
  requestAnimationFrame(pas);
}
const regard = new IntersectionObserver((l) => {
  for (const { target, isIntersecting } of l) if (isIntersecting) { regard.unobserve(target); vus.add(target.dataset.direct); monter(target.dataset.direct); }
});
for (const e of Object.values(chiffres)) regard.observe(e);

// ─── Les cadres : d'autres tableaux à chaque ouverture ──────────────────

const cadres = document.querySelector(".hero-covers");
let reserve = [];
const adresseTableau = ([expo, image]) => ({ image: `${base}tableaux/${expo}/${image}`, page: `${pages}${expo}/oeuvres/${image.replace(/\.\w+$/, "")}/` });

function encadrer(cadre, { image, titre, artiste, page }) {
  const lien = balise("a", "cadre-toile");
  lien.href = page;
  lien.tabIndex = -1;
  image.alt = "";
  image.style.aspectRatio = Math.min(1.5, Math.max(cadre.classList.contains("c0") ? 1 : 0.74, image.naturalWidth / image.naturalHeight));
  image.dataset.ok = "";
  const cartel = balise("span", "cadre-cartel");
  cartel.append(balise("strong", "", titre), balise("span", "", artiste));
  lien.append(image, cartel);
  cadre.replaceChildren(lien);
}

async function prochain() {
  for (let essai = 0; essai < 6 && reserve.length; essai++) {
    const choisi = reserve.pop(), image = await charger(choisi.image);
    if (image) return { ...choisi, image };
  }
  return null;
}

async function animerCadres(vitrine) {
  reserve = melanger(vitrine).map((t) => ({ ...adresseTableau(t), titre: t[2], artiste: t[3] }));
  const quatre = [...cadres.querySelectorAll(".cover-frame")];
  await Promise.all(quatre.map(async (cadre) => { const o = await prochain(); if (o) encadrer(cadre, o); }));
  cadres.classList.add("prets");
  if (calme) return;
  // Puis l'un après l'autre, les cadres se retournent sur une autre œuvre.
  for (let i = 0; ; i++) {
    await attendre(3200);
    if (document.hidden || cadres.matches(":hover") || cadres.getBoundingClientRect().bottom < 0) continue;
    const cadre = quatre[i % quatre.length], o = await prochain();
    if (!o) return;
    cadre.classList.add("tourne");
    await attendre(420);
    encadrer(cadre, o);
    cadre.classList.remove("tourne");
  }
}

/** Les cartes des expositions : une œuvre au hasard, et une autre de temps en temps. */
function animerCartes(vitrine) {
  const parExpo = Map.groupBy ? Map.groupBy(vitrine, (t) => t[0]) : vitrine.reduce((m, t) => m.set(t[0], [...(m.get(t[0]) ?? []), t]), new Map());
  const visibles = new Set();
  const changer = async (carte) => {
    const image = carte.querySelector(".ex-cover img"), choix = parExpo.get(carte.id);
    if (!image || !choix) return;
    const t = auHasard(choix), neuve = await charger(adresseTableau(t).image);
    if (!neuve || neuve.src === image.src) return;
    neuve.alt = `${t[2]}, ${t[3]} (${t[4]})`;
    neuve.dataset.ok = "";
    neuve.className = "neuve";
    image.after(neuve);
    setTimeout(() => image.remove(), calme ? 0 : 900);
  };
  const vue = new IntersectionObserver((l) => {
    for (const { target, isIntersecting } of l) {
      if (!isIntersecting) { visibles.delete(target); continue; }
      visibles.add(target);
      if (!target.dataset.change) { target.dataset.change = "1"; changer(target); }
    }
  }, { rootMargin: "300px" });
  for (const carte of document.querySelectorAll(".ex-card")) vue.observe(carte);
  if (!calme) setInterval(() => { if (!document.hidden && visibles.size) changer(auHasard([...visibles])); }, 2600);
}

/** Les cartes suivent la souris, les cadres le regard. */
function animerRelief() {
  if (calme || !matchMedia("(hover: hover)").matches) return;
  addEventListener("pointermove", (e) => {
    cadres.style.setProperty("--rx", `${(0.5 - e.clientY / innerHeight) * 7}deg`);
    cadres.style.setProperty("--ry", `${(e.clientX / innerWidth - 0.5) * 9}deg`);
    const carte = e.target.closest?.(".ex-card");
    if (!carte) return;
    const r = carte.getBoundingClientRect();
    carte.style.setProperty("--rx", `${(0.5 - (e.clientY - r.top) / r.height) * 7}deg`);
    carte.style.setProperty("--ry", `${((e.clientX - r.left) / r.width - 0.5) * 7}deg`);
  }, { passive: true });
}

// ─── Le fil : les œuvres qui arrivent des musées ────────────────────────

const fil = document.getElementById("fil"), rail = fil.querySelector(".fil-rail"), annonce = bloc.querySelector(".direct-texte"), detail = bloc.querySelector(".direct-detail");
const attente = [];
let plan = null, etats = null, tirage = [];

/** Un morceau de liste au hasard : quelques-unes de ses œuvres, dont l'image répond. */
async function puiser() {
  if (!tirage.length) {
    // Un musée grand ou petit a sa chance ; ceux qui servent eux-mêmes leurs images reviennent plus souvent que ceux
    // dont elles sont toutes chez Wikimedia.
    const presents = plan.musees.filter((m) => etats.has(m.cle)), chezEux = presents.filter((m) => !m.vignette.includes("wikimedia"));
    const autres = melanger(presents.filter((m) => m.vignette.includes("wikimedia"))).slice(0, Math.ceil(chezEux.length / 2));
    tirage = melanger([...chezEux, ...autres]).map((m) => [m, auHasard(morceaux(m, etats.get(m.cle).oeuvres))]);
  }
  const [m, adresse] = tirage.pop();
  annonce.textContent = dire("cherche", m.nom);
  detail.textContent = m.ville;
  bloc.dataset.etat = "cherche";
  const lue = await fetch(adresse).then((r) => (r.ok ? r.json() : null)).catch(() => null), liste = lue && (m.liste ? lue[m.liste] : lue);
  if (!liste?.length) return;
  const choisies = [];
  for (let essai = 0; essai < 60 && choisies.length < 9; essai++) {
    const o = oeuvre(auHasard(liste), m, null);
    if (o?.titre && !choisies.some((x) => x.id === o.id)) choisies.push(o);
  }
  const pretes = [];
  // Chacune entre dans le fil dès qu'elle est là.
  await chargerToutes(choisies, async (o) => { const image = await charger(o.vignette); if (image) { pretes.push({ o, m }); attente.push({ o, m, image }); fil.hidden = false; } });
  // Les plus belles surprises vont aussi dans les cadres.
  for (const { o } of pretes.slice(0, 2)) reserve.splice(Math.floor(Math.random() * 5) + Math.max(0, reserve.length - 5), 0, { image: o.grande ?? o.vignette, titre: o.titre, artiste: `${o.artiste === INCONNU ? "" : `${o.artiste} · `}${m.nom}`, page: lienOeuvre(o) });
  annonce.textContent = dire("trouvees", m.nom, nombre(etats.get(m.cle).oeuvres));
  detail.textContent = pretes.slice(0, 3).map(({ o }) => o.titre).join(" · ");
  bloc.dataset.etat = "direct";
}

const lienOeuvre = (o) => `${pages}collections/#/${o.artiste === INCONNU ? `musee/${o.musee}` : `artiste/${encodeURIComponent(o.artiste)}`}`;

function vignette({ o, m, image }) {
  const a = balise("a", "fil-oeuvre");
  a.href = lienOeuvre(o);
  image.alt = o.titre;
  image.dataset.ok = "";
  image.style.aspectRatio = Math.min(2, Math.max(0.6, image.naturalWidth / image.naturalHeight));
  const texte = balise("span");
  texte.append(balise("strong", "", o.titre), balise("span", "", o.artiste === INCONNU ? m.nom : o.artiste));
  a.append(image, texte);
  return a;
}

async function animerFil() {
  const passees = [];
  const largeur = () => rail.scrollWidth;
  const garnir = () => {
    while (attente.length && largeur() + decalage < innerWidth * 1.4) { const x = attente.shift(); passees.push(x); rail.append(vignette(x)); }
    // Plus rien en attente : celles déjà passées reviennent, le fil ne s'arrête jamais.
    if (!attente.length && passees.length > 24 && largeur() + decalage < innerWidth * 1.2) { const x = passees.shift(); passees.push(x); rail.append(vignette({ ...x, image: x.image.cloneNode() })); }
  };
  let decalage = 0, avant = performance.now(), survol = false;
  fil.addEventListener("pointerenter", (e) => { survol = e.pointerType === "mouse"; });
  fil.addEventListener("pointerleave", () => { survol = false; });
  fil.addEventListener("focusin", () => { survol = true; });
  fil.addEventListener("focusout", () => { survol = false; });
  const image = (t) => {
    const dt = Math.min(0.1, (t - avant) / 1000);
    avant = t;
    if (!survol && rail.childElementCount) {
      decalage -= dt * 46;
      const premier = rail.firstElementChild, pas = premier.offsetWidth + parseFloat(getComputedStyle(rail).columnGap || 0);
      if (-decalage > pas && largeur() + decalage > innerWidth) { premier.remove(); decalage += pas; }
      rail.style.transform = `translate3d(${decalage}px,0,0)`;
    }
    garnir();
    requestAnimationFrame(image);
  };
  if (calme) { fil.classList.add("calme"); setInterval(garnir, 1000); } else requestAnimationFrame(image);
  // De quoi garnir le fil tout de suite, puis un musée toutes les quelques secondes, tant qu'on regarde.
  await Promise.all([puiser(), puiser()]);
  for (let i = 0; ; i++) {
    await attendre(i < 12 ? 5000 : 20_000);
    if (!document.hidden && !document.documentElement.dataset.economie && attente.length < 30) await puiser();
  }
}

// ─── Les nouvelles des musées ───────────────────────────────────────────

const relire = (cle) => { try { return JSON.parse(localStorage.getItem(cle)); } catch { return null; } };
let avantLui = null;

/** Les derniers chiffres exacts : ceux de la page des collections, sinon ceux de la publication (outils/chiffres.mjs). */
const chiffresConnus = async () => relire("arteon-chiffres")
  ?? await fetch(new URL("chiffres.json", import.meta.url), { cache: "no-cache" }).then((r) => (r.ok ? r.json() : null)).catch(() => null);

async function verifier() {
  try {
    plan ??= await lirePlan();
    // Une liste qui n'a pas répondu garde ce qu'on en savait.
    etats = new Map([...(etats ?? []), ...await lireEtats(plan)]);
    const total = [...etats.values()].reduce((s, e) => s + e.oeuvres, 0);
    // Ce qui est arrivé depuis la dernière visite, gardée dans ce navigateur.
    const garde = avantLui ?? relire("arteon-direct"), noms = new Map(plan.musees.map((m) => [m.cle, m.nom]));
    const arrivees = garde ? [...etats].map(([cle, e]) => [cle, e.oeuvres - (garde[cle] ?? 0)]).filter(([, n]) => n > 0).sort((a, b) => b[1] - a[1]) : [];
    avantLui = Object.fromEntries([...etats].map(([cle, e]) => [cle, e.oeuvres]));
    try { localStorage.setItem("arteon-direct", JSON.stringify(avantLui)); } catch { /* navigation privée */ }
    // Les listes ont quelques œuvres encore protégées : on part du dernier compte exact.
    const connus = await chiffresConnus();
    // Et on n'annonce jamais moins : un compte en dessous veut dire qu'une liste manque.
    compter("oeuvres", propres + (connus ? connus.oeuvres + Math.max(0, total - connus.attendues) : total));
    compter("musees", etats.size);
    if (connus) compter("artistes", connus.artistes);
    const plus = arrivees.reduce((s, [, n]) => s + n, 0);
    if (plus) {
      annonce.textContent = dire("arrivees", nombre(plus));
      detail.textContent = arrivees.slice(0, 3).map(([cle, n]) => `${noms.get(cle)} +${nombre(n)}`).join(" · ");
      await attendre(4000);
    }
    return true;
  } catch {
    bloc.dataset.etat = "horsligne";
    annonce.textContent = textes.horsligne;
    detail.textContent = "";
    return false;
  }
}

const vitrine = fetch(new URL(`vitrine-${langue}.json`, import.meta.url)).then((r) => r.json()).catch(() => []);
vitrine.then((v) => { if (v.length) { animerCartes(v); return animerCadres(v); } }).finally(() => cadres.classList.add("prets"));
animerRelief();
let filLance = false;
const suivre = async () => { if (await verifier() && !filLance) { filLance = true; animerFil(); } };
suivre();
setInterval(() => { if (!document.hidden) suivre(); }, 5 * 60_000);
document.addEventListener("visibilitychange", () => { if (!document.hidden) suivre(); });
addEventListener("online", suivre);
