// Ouvre les collections dans un vrai navigateur, comme un visiteur, et compte les images reçues à l'écran.
// Usage : node outils/verifier_images.mjs <adresse du site> [musée…]   (demande playwright, et Chrome)
// Ne fait qu'avertir : un musée peut refuser l'adresse de la machine sans refuser celle des visiteurs.

import { createRequire } from "node:module";
const { chromium } = createRequire(process.cwd() + "/")(process.env.PLAYWRIGHT ?? "playwright-core");

const [, , adresse, ...choix] = process.argv, site = adresse.replace(/\/$/, "");
const musees = choix.length ? choix : ["orsay", "louvre", "chicago", "cleveland", "washington"];
const navigateur = await chromium.launch(process.env.PLAYWRIGHT ? {} : { channel: "chrome" });
await Promise.all(musees.map(async (musee) => {
  const page = await (await navigateur.newContext({ viewport: { width: 1100, height: 800 } })).newPage(), refus = {};
  page.on("requestfailed", (r) => { if (r.resourceType() === "image") { const h = new URL(r.url()).host; refus[h] = (refus[h] ?? 0) + 1; } });
  await page.goto(`${site}/collections/#/musee/${musee}`);
  await page.waitForSelector(".monde-direct-grille .monde-direct-carte", { timeout: 40_000 }).catch(() => {});
  await page.evaluate(() => document.querySelector(".monde-direct-grille")?.scrollIntoView());
  let vu = [0, 0];
  for (let i = 0; i < 12 && !(vu[1] && vu[0] === vu[1]); i++) {
    await page.waitForTimeout(2000);
    vu = await page.$$eval(".monde-direct-grille .monde-direct-carte img", (l) => {
      const a = l.filter((x) => { const r = x.getBoundingClientRect(); return r.height && r.bottom > 0 && r.top < innerHeight; });
      return [a.filter((x) => x.naturalWidth > 9).length, a.length];
    });
  }
  console.log(`${vu[1] && vu[0] >= vu[1] * 0.8 ? "" : "::warning::"}${musee} : ${vu[0]} images sur ${vu[1]} à l'écran, refus ${JSON.stringify(refus)}`);
}));
await navigateur.close();
