// Aucune image des musées n'est copiée sur le site : elles viennent d'eux, à chaque fois. Un serveur à qui on en
// demande cinquante d'un coup les refuse toutes : chacun a donc sa file, quelques images en même temps, celles
// qu'on regarde d'abord. S'il refuse quand même, la file souffle un peu, puis redemande. Une image refusée quatre
// fois est dite perdue (événement « perdue »), et la page fait sans elle.

import { secours } from "./commons.js";

const ENSEMBLE = 4, ESSAIS = 4, files = new Map();

const regard = new IntersectionObserver((vues) => {
  for (const { target: image, isIntersecting } of vues) {
    const { file } = image.demande;
    // Sortie de l'écran avant son tour : les autres passent devant.
    if (isIntersecting) file.attente.push(image); else file.attente = file.attente.filter((x) => x !== image);
    avancer(file);
  }
}, { rootMargin: "500px" });

/** Demande `adresse` pour cette image, quand elle approche de l'écran et que c'est son tour. */
export function poser(image, adresse) {
  const serveur = new URL(adresse, location.href).host;
  if (!files.has(serveur)) files.set(serveur, { attente: [], enCours: 0, repos: 0, refus: 0 });
  image.demande = { adresse, essais: 0, file: files.get(serveur) };
  regard.observe(image);
}

function avancer(file) {
  const attendre = file.repos - performance.now();
  if (attendre > 0) {
    file.reveil ??= setTimeout(() => { file.reveil = null; avancer(file); }, attendre + 20);
    return;
  }
  // Après un refus, une seule image tâte le terrain.
  while (file.attente.length && file.enCours < (file.refus ? 1 : ENSEMBLE)) demander(file, file.attente.shift());
}

function demander(file, image) {
  const { demande } = image;
  regard.unobserve(image);
  file.enCours++;
  const finie = (recue) => {
    clearTimeout(garde);
    image.onload = image.onerror = null;
    file.enCours--;
    if (recue) {
      file.refus = 0;
    } else if (++demande.essais >= ESSAIS) {
      image.dispatchEvent(new Event("perdue"));
    } else {
      file.refus++;
      file.repos = performance.now() + Math.min(8000, 1100 * 1.6 ** (file.refus - 1)) * (0.9 + Math.random() * 0.3);
      image.removeAttribute("src");
      regard.observe(image);
    }
    avancer(file);
  };
  // Un serveur muet ne bloque pas la file.
  const garde = setTimeout(() => finie(false), 20_000);
  image.onload = () => finie(true);
  image.onerror = () => finie(false);
  // La dernière fois, par l'adresse officielle.
  image.src = demande.essais === ESSAIS - 1 ? secours(demande.adresse) : demande.adresse;
}

// Les images écrites dans la page elle-même : redemandées trois fois, de plus en plus tard.
const DELAIS = [1500, 5000, 15_000], essais = new WeakMap();

document.addEventListener("error", ({ target: image }) => {
  if (image?.tagName !== "IMG" || image.demande || !image.src || new URL(image.src).origin === location.origin) return;
  const n = essais.get(image) ?? 0, adresse = image.src;
  essais.set(image, n + 1);
  if (n >= DELAIS.length) { image.dispatchEvent(new Event("perdue")); return; }
  setTimeout(() => {
    // Entre-temps, l'image a pu changer ou quitter la page.
    if (!image.isConnected || image.src !== adresse) return;
    image.removeAttribute("data-ok");
    image.src = "";
    // Une fois sur deux par l'adresse officielle.
    image.src = n % 2 ? adresse : secours(adresse);
  }, DELAIS[n] * (0.7 + Math.random() * 0.6));
}, true);
