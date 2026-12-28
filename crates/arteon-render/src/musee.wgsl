// Le musée : des lampes sous le plafond, une lumière d'ambiance, et quatre surfaces (uni, parquet,
// plâtre, toile). Les motifs sont calculés ici : aucune image à télécharger pour le bâtiment.

const LAMPES: u32 = 16u;
const PI: f32 = 3.14159265;

struct Lampe {
    // La place, et la portée en mètres.
    place: vec4<f32>,
    // La puissance (lumens, déjà rapportée à l'exposition), dans x.
    puissance: vec4<f32>,
};

struct Vue {
    matrice: mat4x4<f32>,
    // L'œil, et 1 dans w si l'image doit être convertie en sRGB ici.
    oeil: vec4<f32>,
    // La lumière d'ambiance (x) et le nombre de lampes (y).
    lumiere: vec4<f32>,
    lampes: array<Lampe, LAMPES>,
};

@group(0) @binding(0) var<uniform> vue: Vue;
@group(1) @binding(0) var image: texture_2d<f32>;
@group(1) @binding(1) var filtre: sampler;

struct Entree {
    @location(0) position: vec3<f32>,
    @location(1) normale: vec3<f32>,
    @location(2) couleur: vec4<f32>,
    @location(3) matiere: vec4<u32>,
    @location(4) uv: vec2<f32>,
};

struct Point {
    @builtin(position) ecran: vec4<f32>,
    @location(0) place: vec3<f32>,
    @location(1) normale: vec3<f32>,
    @location(2) couleur: vec3<f32>,
    @location(3) uv: vec2<f32>,
    @location(4) @interpolate(flat) matiere: vec4<u32>,
};

@vertex
fn sommet(e: Entree) -> Point {
    var p: Point;
    p.ecran = vue.matrice * vec4(e.position, 1.0);
    p.place = e.position;
    p.normale = e.normale;
    p.couleur = lineaire(e.couleur.rgb);
    p.uv = e.uv;
    p.matiere = e.matiere;
    return p;
}

fn lineaire(c: vec3<f32>) -> vec3<f32> {
    return select(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, c <= vec3(0.04045));
}

fn srgb(c: vec3<f32>) -> vec3<f32> {
    return select(1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, c * 12.92, c <= vec3(0.0031308));
}

// Les lumières fortes se tassent au lieu de brûler, sans changer de teinte ; les autres ne bougent pas.
fn tasser(c: vec3<f32>) -> vec3<f32> {
    let seuil = 0.5;
    let m = max(c.r, max(c.g, c.b));
    if m <= seuil { return c; }
    return c * (seuil + (1.0 - seuil) * (1.0 - exp((seuil - m) / (1.0 - seuil)))) / m;
}

fn hasard(p: vec2<f32>) -> f32 {
    let q = fract(vec3(p.xyx) * 0.1031);
    let r = q + dot(q, q.yzx + 33.33);
    return fract((r.x + r.y) * r.z);
}

fn bruit(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = p - i;
    let u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hasard(i), hasard(i + vec2(1.0, 0.0)), u.x),
               mix(hasard(i + vec2(0.0, 1.0)), hasard(i + vec2(1.0, 1.0)), u.x), u.y);
}

// Des lames de 14 cm sur 1,6 m, décalées d'une rangée à l'autre ; leur ton varie, leurs joints sont
// sombres. Au loin, les joints s'effacent : sinon ils scintillent.
fn parquet(p: vec2<f32>, finesse: f32) -> f32 {
    let rang = floor(p.x / 0.14);
    let z = p.y + hasard(vec2(rang, 7.0)) * 1.6;
    let lame = floor(z / 1.6);
    let ton = 0.86 + 0.22 * hasard(vec2(rang, lame));
    let veines = 0.94 + 0.1 * bruit(vec2(p.x * 90.0, z * 3.0));
    let bord = min(fract(p.x / 0.14), 1.0 - fract(p.x / 0.14)) * 0.14;
    let bout = min(fract(z / 1.6), 1.0 - fract(z / 1.6)) * 1.6;
    let joint = 1.0 - 0.45 * (1.0 - smoothstep(0.0, 0.002 + finesse, min(bord, bout))) * clamp(0.004 / (0.002 + finesse), 0.0, 1.0);
    return ton * mix(veines, 0.99, clamp(finesse * 60.0, 0.0, 1.0)) * joint;
}

fn platre(p: vec2<f32>) -> f32 {
    return 0.96 + 0.05 * bruit(p * 1.7) + 0.03 * bruit(p * 9.0);
}

// La lumière d'une lampe sur un point : d'où elle vient, et sa force (w) ; 0 si elle est trop loin, ou derrière.
fn recu(lampe: Lampe, place: vec3<f32>, n: vec3<f32>) -> vec4<f32> {
    let vers = lampe.place.xyz - place;
    let d2 = max(dot(vers, vers), 0.01);
    // La lumière s'éteint doucement au bout de sa portée.
    let loin = d2 / (lampe.place.w * lampe.place.w);
    if loin >= 1.0 || dot(n, vers) <= 0.0 { return vec4(0.0); }
    let l = vers / sqrt(d2);
    let bout = 1.0 - loin * loin;
    return vec4(l, lampe.puissance.x / (4.0 * PI * d2) * bout * bout * dot(n, l));
}

// L'ambiance vient surtout d'en haut : le dessous des choses est un peu plus sombre.
fn ambiance(n: vec3<f32>) -> f32 {
    return vue.lumiere.x * (0.9 + 0.1 * n.y);
}

fn sortie(c: vec3<f32>) -> vec4<f32> {
    let borne = clamp(c, vec3(0.0), vec3(1.0));
    if vue.oeil.w > 0.5 { return vec4(srgb(borne), 1.0); }
    return vec4(borne, 1.0);
}

// Une œuvre garde ses couleurs : l'éclairage la nuance à peine, sans la délaver, et sans reflet.
@fragment
fn toile(p: Point) -> @location(0) vec4<f32> {
    let peinture = textureSample(image, filtre, p.uv).rgb;
    let n = normalize(p.normale);
    var lumiere = ambiance(n);
    for (var i = 0u; i < u32(vue.lumiere.y); i++) {
        lumiere += recu(vue.lampes[i], p.place, n).w / PI;
    }
    return sortie(peinture * clamp(0.75 + 0.25 * lumiere, 0.8, 1.02));
}

// Tout le reste : le bâtiment, les cadres, les sculptures.
@fragment
fn couleur(p: Point) -> @location(0) vec4<f32> {
    // Le calcul qui dépend des pixels voisins, d'abord : il ne supporte aucune condition.
    let finesse = max(fwidth(p.place.x), fwidth(p.place.z));

    let n = normalize(p.normale);
    let v = normalize(vue.oeil.xyz - p.place);
    let motif = p.matiere.x;
    let rugosite = max(f32(p.matiere.y) / 255.0, 0.08);
    let metal = f32(p.matiere.z) / 255.0;

    var base = p.couleur;
    if motif == 1u {
        base *= parquet(p.place.xz, finesse);
    } else if motif == 2u {
        let a = abs(n);
        let plan = select(select(p.place.xy, p.place.zy, a.x > 0.5), p.place.xz, a.y > 0.5);
        base *= platre(plan);
    }

    // Les lampes : diffus et reflet (GGX).
    let reflet0 = mix(vec3(0.04), base, metal);
    let nv = max(dot(n, v), 1e-3);
    let a2 = pow(rugosite, 4.0);
    let k = (rugosite + 1.0) * (rugosite + 1.0) / 8.0;
    var diffus = 0.0;
    var reflet = vec3(0.0);
    for (var i = 0u; i < u32(vue.lumiere.y); i++) {
        let lumiere = recu(vue.lampes[i], p.place, n);
        let puissance = lumiere.w;
        if puissance <= 0.0 { continue; }
        let l = lumiere.xyz;
        let nl = dot(n, l);
        diffus += puissance / PI;
        let h = normalize(l + v);
        let nh = max(dot(n, h), 0.0);
        let q = nh * nh * (a2 - 1.0) + 1.0;
        let ombre = 1.0 / ((nl * (1.0 - k) + k) * (nv * (1.0 - k) + k) * 4.0);
        let rase = 1.0 - max(dot(h, v), 0.0);
        let fresnel = reflet0 + (1.0 - reflet0) * (rase * rase * rase * rase * rase);
        reflet += puissance * a2 / (PI * q * q) * ombre * fresnel;
    }
    let lumiere = diffus * (1.0 - metal) + ambiance(n);
    return sortie(tasser(base * lumiere + reflet));
}
