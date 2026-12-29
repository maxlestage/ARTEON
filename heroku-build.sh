#!/usr/bin/env bash
# Construit ARTEON sur Heroku, une fois que le buildpack emk/rust a installé Rust (voir
# RustConfig) : les expositions éphémères de la semaine, le serveur, les îlots 3D en
# WebAssembly, puis les données des expositions à côté. Le Procfile lance ensuite
# target/release/arteon. Marche aussi à la main, depuis le dépôt : ./heroku-build.sh
set -euo pipefail
cd "$(dirname "$0")"

# Les variables de configuration de l'application (Heroku → Settings → Config Vars) :
# le buildpack les passe dans ENV_DIR.
config() {
  local name=$1 default=$2
  if [ -n "${!name:-}" ]; then echo "${!name}"
  elif [ -n "${ENV_DIR:-}" ] && [ -f "$ENV_DIR/$name" ]; then cat "$ENV_DIR/$name"
  else echo "$default"; fi
}

# Si Paquets ou ses dépôts deviennent privés : un jeton GitHub qui peut les lire, dans la
# variable REPOS_TOKEN. Il ne figure dans aucune adresse.
REPOS_TOKEN=$(config REPOS_TOKEN "")
if [ -n "$REPOS_TOKEN" ]; then
  export REPOS_TOKEN CARGO_NET_GIT_FETCH_WITH_CLI=true GIT_CONFIG_COUNT=1 \
    GIT_CONFIG_KEY_0=credential.https://github.com.helper \
    GIT_CONFIG_VALUE_0='!f() { test "$1" = get && echo username=x-access-token && echo "password=$REPOS_TOKEN"; }; f'
fi

# Cargo compile dans le cache du buildpack (CARGO_TARGET_DIR) : il est gardé d'un
# déploiement à l'autre, avec celui des expositions (arteon-cache).
target="${CARGO_TARGET_DIR:-target}"

echo "-----> Expositions éphémères de la semaine"
if [ "$(config EPHEMERES 1)" = 1 ] && command -v python3 > /dev/null; then
  timeout 300 python3 outils/ephemeres.py || echo "       pas d'exposition éphémère cette fois"
else
  echo "       désactivées (EPHEMERES=0) ou Python absent"
fi

echo "-----> Les musées de la page en direct"
python3 outils/moisson.py public/direct/moisson.json || echo "       (elle lira ceux du dépôt)"

echo "-----> Le serveur"
cargo build --release --bin arteon
mkdir -p target/release
if [ "$target" != target ]; then
  cp "$target/release/arteon" target/release/
fi

# Les données des expositions (mosaïques, sculptures, textes), écrites par build.rs dans
# le dossier de compilation : copiées dans l'application (ARTEON_DONNEES, voir Procfile).
# Le dossier de sortie de build.rs, tel que Cargo le donne (son emplacement change avec
# les versions de Cargo et le build-dir) ; à défaut, l'ancien emplacement.
out_dir() {
  local id
  id=$(cargo metadata --no-deps --format-version 1 | python3 -c '
import json, sys
print(next(p["id"] for p in json.load(sys.stdin)["packages"] if p["name"] == "arteon"))')
  cargo build --release --bin arteon --message-format=json 2> /dev/null | python3 -c '
import json, sys
for ligne in sys.stdin:
    m = json.loads(ligne)
    if m.get("reason") == "build-script-executed" and m.get("package_id") == sys.argv[1]:
        print(m["out_dir"])' "$id" | tail -1
}
donnees=""
dossier=$(out_dir || true)
[ -n "$dossier" ] && [ -d "$dossier/donnees" ] && donnees="$dossier/donnees"
[ -n "$donnees" ] || donnees=$(ls -td "$target"/release/build/arteon-*/out/donnees 2> /dev/null | head -1 || true)
if [ -z "$donnees" ]; then
  # Le cache du buildpack a gardé l'empreinte de build.rs mais perdu son dossier de sortie :
  # Cargo croit les données à jour et ne relance pas build.rs (déploiements du 19/11 à
  # 08 h 23 et 08 h 26 UTC). On force build.rs à tourner de nouveau.
  echo "       données des expositions absentes du cache : build.rs relancé"
  touch build.rs
  cargo build --release --bin arteon
  dossier=$(out_dir || true)
  donnees="$dossier/donnees"
  [ -d "$donnees" ] || donnees=$(ls -td "$target"/release/build/arteon-*/out/donnees | head -1)
fi
rm -rf donnees
cp -r "$donnees" donnees
echo "       target/release/arteon et donnees/ ($(ls donnees | wc -l) fichiers) prêts"

echo "-----> Les îlots 3D (WebAssembly)"
rustup target add wasm32-unknown-unknown
cargo build --lib --target wasm32-unknown-unknown --profile wasm-release

# wasm-bindgen doit avoir la version de Cargo.lock : un binaire publié, ou compilé s'il
# ne peut pas être téléchargé.
version=$(grep -A1 '^name = "wasm-bindgen"$' Cargo.lock | sed -n 's/^version = "\(.*\)"$/\1/p')
bin="$target/wasm-bindgen-$version"
if [ ! -x "$bin/wasm-bindgen" ]; then
  mkdir -p "$bin"
  curl -sSfL "https://github.com/wasm-bindgen/wasm-bindgen/releases/download/${version}/wasm-bindgen-${version}-x86_64-unknown-linux-musl.tar.gz" \
    | tar -xz --strip-components=1 -C "$bin" \
    || cargo install wasm-bindgen-cli --version "$version" --locked --root "$bin" --bin wasm-bindgen
  [ -x "$bin/wasm-bindgen" ] || mv "$bin/bin/wasm-bindgen" "$bin/"
fi
rm -rf pkg
"$bin/wasm-bindgen" --target web --no-typescript --remove-name-section --remove-producers-section \
  --out-dir pkg "$target/wasm32-unknown-unknown/wasm-release/arteon.wasm"
echo "       îlots prêts dans pkg/"

# Les images de partage (Open Graph) de l'accueil et de chaque exposition, dans les six
# langues (outils/partage.py, d'après le site exporté), servies à /partage/. Si elles ne
# peuvent pas être faites (Python ou Pillow absents), les pages partagent l'image de leur
# œuvre : le déploiement continue.
echo "-----> Les images de partage"
cartes() {
  local tmp=$1
  command -v python3 > /dev/null || { echo "       pas de Python"; return 1; }
  if ! python3 -c "import PIL" 2> /dev/null; then
    # Pas de pip sur la pile Heroku : la roue de Pillow pour ce Python, prise sur PyPI et
    # dépliée à part (bibliothèque standard seulement).
    python3 - "$tmp/py" << 'PY' || return 1
import json, sys, sysconfig, urllib.request, zipfile, io
version = f"cp{sys.version_info.major}{sys.version_info.minor}"
infos = json.load(urllib.request.urlopen("https://pypi.org/pypi/pillow/json", timeout=60))
roues = [f for f in infos["urls"] if f["filename"].endswith(".whl") and f"-{version}-" in f["filename"]
         and "manylinux" in f["filename"] and "x86_64" in f["filename"]]
if not roues:
    sys.exit(f"pas de roue Pillow pour {version}")
octets = urllib.request.urlopen(roues[0]["url"], timeout=120).read()
zipfile.ZipFile(io.BytesIO(octets)).extractall(sys.argv[1])
print("       Pillow :", roues[0]["filename"])
PY
    export PYTHONPATH="$tmp/py"
  fi
  ARTEON_DONNEES=donnees timeout 600 target/release/arteon export "$tmp/site" > /dev/null || return 1
  timeout 600 python3 outils/partage.py "$tmp/site" "$(config SITE_URL https://arteon-a0yh.onrender.com)" || return 1
  [ -d "$tmp/site/partage" ] || return 1
  rm -rf public/partage
  cp -r "$tmp/site/partage" public/partage
  echo "       $(find public/partage -name '*.jpg' | wc -l) cartes dans public/partage/"
}
tmp_cartes=$(mktemp -d)
cartes "$tmp_cartes" || echo "       pas d'images de partage cette fois (les pages partagent l'image de leur œuvre)"
rm -rf "$tmp_cartes"
