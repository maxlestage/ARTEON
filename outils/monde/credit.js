// Qui a photographié une œuvre, et sous quelle licence : la page de son fichier sur Wikimedia
// Commons le dit (comme PhotoCredit.swift dans l'application). La reproduction d'un tableau y est
// du domaine public comme lui ; la photographie d'une sculpture appartient à son auteur, qu'il
// faut citer (CC BY, CC BY-SA). Rien pour une image qui vient d'un musée.

import { echapper, t } from "./commun.js";

/** Le nom du fichier d'une image de Wikimedia Commons, ou null. */
export function fichierCommons(image) {
  let u;
  try { u = new URL(image); } catch { return null; }
  const parts = u.pathname.split("/").filter(Boolean).map((p) => { try { return decodeURIComponent(p); } catch { return p; } });
  if (u.hostname === "commons.wikimedia.org") {
    const i = parts.indexOf("Special:FilePath");
    return i < 0 ? null : parts.slice(i + 1).join("/") || null;
  }
  // …/wikipedia/commons/a/ab/Nom.jpg, ou …/commons/thumb/a/ab/Nom.jpg/250px-Nom.jpg
  if (u.hostname === "upload.wikimedia.org" && parts.includes("commons")) {
    const reste = parts.slice(parts.indexOf("commons") + 1);
    return (reste[0] === "thumb" ? reste[3] : reste[2]) ?? null;
  }
  return null;
}

/** L'auteur est écrit en HTML (un lien vers sa page) : seulement le texte. */
const texte = (html) => {
  const doc = new DOMParser().parseFromString(html ?? "", "text/html");
  doc.querySelectorAll("style, script").forEach((e) => e.remove());
  return doc.body.textContent.replace(/\s+/g, " ").trim();
};

const demandes = new Map();
function demander(fichier) {
  if (!demandes.has(fichier)) {
    const q = new URLSearchParams({ action: "query", format: "json", formatversion: "2", origin: "*", prop: "imageinfo",
      iiprop: "extmetadata", iiextmetadatafilter: "Artist|Attribution|LicenseShortName|LicenseUrl", titles: `File:${fichier}` });
    demandes.set(fichier, fetch(`https://commons.wikimedia.org/w/api.php?${q}`)
      .then((r) => { if (!r.ok) throw new Error(r.status); return r.json(); })
      .then((r) => r.query?.pages?.[0]?.imageinfo?.[0]?.extmetadata ?? null)
      .catch(() => { demandes.delete(fichier); return null; }));
  }
  return demandes.get(fichier);
}

/** Écrit le crédit de `image` dans `place` : le lien vers le fichier tout de suite, puis son
 *  auteur et sa licence. */
export async function crediter(place, image) {
  const fichier = place && fichierCommons(image);
  if (!fichier) return;
  const lienHtml = (adresse, nom) => `<a href="${echapper(adresse)}" target="_blank" rel="noopener">${nom} ↗</a>`;
  const page = lienHtml(`https://commons.wikimedia.org/wiki/File:${encodeURIComponent(fichier.replace(/ /g, "_"))}`,
    t("L'image sur Wikimedia Commons", "The image on Wikimedia Commons", "La imagen en Wikimedia Commons"));
  place.innerHTML = page;
  const m = await demander(fichier);
  if (!m || !place.isConnected) return;
  const licence = texte(m.LicenseShortName?.value);
  const ligne = [texte(m.Attribution?.value) || texte(m.Artist?.value),
    licence === "Public domain" ? t("domaine public", "public domain", "dominio público") : licence].filter(Boolean).join(" · ");
  if (!ligne) return;
  const url = texte(m.LicenseUrl?.value);
  place.innerHTML = [echapper(t(`Image : ${ligne}`, `Image: ${ligne}`, `Imagen: ${ligne}`)),
    /^https?:\/\//.test(url) && lienHtml(url, t("Le texte de la licence", "The licence text", "El texto de la licencia")), page].filter(Boolean).join(" · ");
}
