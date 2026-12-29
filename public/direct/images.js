// Aucune image des musées n'est copiée sur le site : elles viennent d'eux, à chaque fois. Un musée très demandé
// refuse parfois un instant : l'image est redemandée, trois fois, de plus en plus tard. Ensuite seulement elle est
// dite perdue (événement « perdue »), et la page fait sans elle.

import { secours } from "./commons.js";

const DELAIS = [1500, 5000, 15_000], essais = new WeakMap();

document.addEventListener("error", ({ target: image }) => {
  if (image?.tagName !== "IMG" || !image.src || new URL(image.src).origin === location.origin) return;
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
