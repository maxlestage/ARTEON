// L'adresse directe d'une vignette de Wikimedia Commons. « Special:FilePath » y mène aussi, mais par deux
// redirections que Wikimedia compte et limite vite ; elle reste le secours (images.js). Le dossier d'une image est
// le début de l'empreinte MD5 de son nom.

const K = Array.from({ length: 64 }, (_, i) => Math.floor(Math.abs(Math.sin(i + 1)) * 2 ** 32) | 0);
const TOURS = [[7, 12, 17, 22], [5, 9, 14, 20], [4, 11, 16, 23], [6, 10, 15, 21]];

export function md5(texte) {
  const octets = new TextEncoder().encode(texte), n = octets.length;
  const mots = new Int32Array((((n + 8) >> 6) + 1) * 16);
  octets.forEach((o, i) => { mots[i >> 2] |= o << (i % 4 * 8); });
  mots[n >> 2] |= 0x80 << (n % 4 * 8);
  mots[mots.length - 2] = n * 8;
  let [a, b, c, d] = [0x67452301, 0xefcdab89 | 0, 0x98badcfe | 0, 0x10325476];
  for (let bloc = 0; bloc < mots.length; bloc += 16) {
    const [a0, b0, c0, d0] = [a, b, c, d];
    for (let i = 0; i < 64; i++) {
      const [f, g] = i < 16 ? [(b & c) | (~b & d), i] : i < 32 ? [(d & b) | (~d & c), (5 * i + 1) % 16] : i < 48 ? [b ^ c ^ d, (3 * i + 5) % 16] : [c ^ (b | ~d), (7 * i) % 16];
      const s = TOURS[i >> 4][i % 4], x = (a + f + K[i] + mots[bloc + g]) | 0;
      [a, d, c, b] = [d, c, b, (b + ((x << s) | (x >>> (32 - s)))) | 0];
    }
    [a, b, c, d] = [(a + a0) | 0, (b + b0) | 0, (c + c0) | 0, (d + d0) | 0];
  }
  return [a, b, c, d].map((v) => [0, 8, 16, 24].map((s) => ((v >>> s) & 255).toString(16).padStart(2, "0")).join("")).join("");
}

const FILEPATH = /^https:\/\/commons\.wikimedia\.org\/wiki\/Special:FilePath\/([^?]+\.(?:jpe?g|png|gif|webp))\?width=(\d+)$/i;

export function vignetteDirecte(adresse) {
  const m = FILEPATH.exec(adresse);
  if (!m) return adresse;
  let nom;
  try { nom = decodeURIComponent(m[1]).trim().replace(/ /g, "_"); } catch { return adresse; }
  nom = nom.charAt(0).toUpperCase() + nom.slice(1);
  const h = md5(nom), ecrit = encodeURIComponent(nom);
  return `https://thumb.wikimedia.org/wikipedia/commons/thumb/${h[0]}/${h.slice(0, 2)}/${ecrit}/${m[2]}px-${ecrit}`;
}

/** L'adresse officielle d'une vignette directe, ou l'adresse telle quelle. */
export function secours(adresse) {
  const m = /^https:\/\/thumb\.wikimedia\.org\/.+\/([^/]+)\/(\d+)px-[^/]+$/.exec(adresse);
  return m ? `https://commons.wikimedia.org/wiki/Special:FilePath/${m[1]}?width=${m[2]}` : adresse;
}
