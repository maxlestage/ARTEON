#!/usr/bin/env bash
# La galerie 3D du site : les expositions dans le nouveau moteur (crates/arteon-web).
#
#   outils/visite.sh <dossier> [exposition…]     une page complète, à servir par n'importe quel serveur de fichiers
#   outils/visite.sh --site <dossier> […]        sans les images, qu'elle prend dans le site, un dossier plus haut
#
# Sans exposition, toutes y sont. Le site montre cette galerie si le dossier « visite » est là quand il
# démarre ou s'exporte (src/main.rs) : `outils/visite.sh --site visite`.
#
# La page ouvre `?exposition=van-gogh#tournesols` : un musée, devant une œuvre, dans la langue du
# navigateur ou dans celle qu'on lui dit (`&langue=en`).
#
# Il faut wasm-bindgen à la version de Cargo.lock.
set -euo pipefail
cd "$(dirname "$0")/.."
site=
if [ "${1:-}" = --site ]; then site=1; shift; fi
sortie=$1
shift
cible=${CARGO_TARGET_DIR:-target}
mkdir -p "$sortie"
cargo build --locked -p arteon-web --target wasm32-unknown-unknown --profile wasm-release
wasm-bindgen --target web --no-typescript --remove-name-section --remove-producers-section \
  --out-dir "$sortie" "$cible/wasm32-unknown-unknown/wasm-release/arteon_web.wasm"
cargo run --quiet --locked --release -p arteon-catalogue --example musees -- "$sortie" "$@"
cargo run --quiet --locked --release -p arteon-catalogue --example textes -- "$sortie" "$@"
if [ -n "$site" ]; then
  sed 's|data-racine=""|data-racine="../"|' crates/arteon-web/page/index.html > "$sortie/index.html"
  grep -q 'data-racine="../"' "$sortie/index.html"
else
  cp crates/arteon-web/page/index.html "$sortie/"
  mkdir -p "$sortie/tableaux"
  for musee in "$sortie"/moteur/*.json; do
    slug=$(basename "$musee" .json)
    if [ -d "public/tableaux/$slug" ]; then cp -R "public/tableaux/$slug" "$sortie/tableaux/"; fi
  done
fi
du -sh "$sortie"
