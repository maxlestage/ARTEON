#!/usr/bin/env bash
# L'essai d'ARTEON 2.0 dans le navigateur : une exposition, le nouveau moteur, rien d'autre.
#
#   outils/alpha.sh <dossier> [exposition]     écrit la page, à servir par n'importe quel serveur de fichiers
#
# Il faut wasm-bindgen à la version de Cargo.lock.
set -euo pipefail
cd "$(dirname "$0")/.."
sortie=$1
slug=${2:-van-gogh}
cible=${CARGO_TARGET_DIR:-target}
mkdir -p "$sortie/tableaux/$slug"
cargo build --locked -p arteon-web --target wasm32-unknown-unknown --profile wasm-release
wasm-bindgen --target web --no-typescript --remove-name-section --remove-producers-section \
  --out-dir "$sortie" "$cible/wasm32-unknown-unknown/wasm-release/arteon_web.wasm"
cargo run --quiet --locked -p arteon-catalogue --example musees -- "$sortie" "$slug"
mv "$sortie/moteur/$slug.json" "$sortie/musee.json"
rmdir "$sortie/moteur"
cp crates/arteon-web/page/index.html "$sortie/"
cp "public/tableaux/$slug/"*.jpg "$sortie/tableaux/$slug/"
du -sh "$sortie/arteon_web_bg.wasm" "$sortie/musee.json"
