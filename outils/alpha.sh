#!/usr/bin/env bash
# L'essai d'ARTEON 2.0 dans le navigateur : les expositions, le nouveau moteur, rien d'autre.
#
#   outils/alpha.sh <dossier> [exposition…]     écrit la page, à servir par n'importe quel serveur de fichiers
#
# Sans exposition, toutes y sont. La page ouvre `?exposition=van-gogh#tournesols` : un musée, devant une œuvre, dans
# la langue du navigateur ou dans celle qu'on lui dit (`&langue=en`).
# Il faut wasm-bindgen à la version de Cargo.lock.
set -euo pipefail
cd "$(dirname "$0")/.."
sortie=$1
shift
cible=${CARGO_TARGET_DIR:-target}
mkdir -p "$sortie/tableaux"
cargo build --locked -p arteon-web --target wasm32-unknown-unknown --profile wasm-release
wasm-bindgen --target web --no-typescript --remove-name-section --remove-producers-section \
  --out-dir "$sortie" "$cible/wasm32-unknown-unknown/wasm-release/arteon_web.wasm"
cargo run --quiet --locked -p arteon-catalogue --example musees -- "$sortie" "$@"
cargo run --quiet --locked -p arteon-catalogue --example textes -- "$sortie" "$@"
cp crates/arteon-web/page/index.html "$sortie/"
for musee in "$sortie"/moteur/*.json; do
  slug=$(basename "$musee" .json)
  if [ -d "public/tableaux/$slug" ]; then cp -R "public/tableaux/$slug" "$sortie/tableaux/"; fi
done
du -sh "$sortie/arteon_web_bg.wasm" "$sortie/moteur" "$sortie/textes" "$sortie/tableaux"
