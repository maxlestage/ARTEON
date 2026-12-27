#!/usr/bin/env bash
# Le nouveau moteur pour l'application iOS : une bibliothèque pour l'appareil, une pour le simulateur.
# Une bibliothèque statique se bâtit sans les outils d'Apple, donc sous Linux.
#
#   outils/moteur_ios.sh <dossier>      écrit <dossier>/iphoneos et <dossier>/iphonesimulator
set -euo pipefail
sortie=$(realpath -m "$1")
cd "$(dirname "$0")/.."
export IPHONEOS_DEPLOYMENT_TARGET=26.0
cible=${CARGO_TARGET_DIR:-target}

batir() {
  local plateforme=$1 triplet=$2
  shift 2
  cargo build "$@" -p arteon-ios --lib --profile ios-release --target "$triplet"
  mkdir -p "$sortie/$plateforme"
  cp "$cible/$triplet/ios-release/libarteon_ios.a" "$sortie/$plateforme/"
}

batir iphoneos aarch64-apple-ios --locked

# wgpu-hal 31.0.1 ferme l'application sur le simulateur : il y essaie des tampons de commandes que Metal
# n'y offre pas (https://github.com/gfx-rs/wgpu/issues/11504). Corrigé dans wgpu, pas encore publié : le
# simulateur, et lui seul, reçoit une copie où cet essai est sauté. À retirer avec la prochaine version.
travail=$(mktemp -d)
cp Cargo.lock "$travail/Cargo.lock"
trap 'cp "$travail/Cargo.lock" Cargo.lock; rm -rf "$travail"' EXIT
source=$(cargo metadata --locked --format-version 1 --filter-platform aarch64-apple-ios-sim \
  | python3 -c 'import json,os,sys; print(next(os.path.dirname(p["manifest_path"]) for p in json.load(sys.stdin)["packages"] if p["name"] == "wgpu-hal"))')
cp -r "$source" "$travail/wgpu-hal"
python3 - "$travail/wgpu-hal/src/metal/adapter.rs" <<'PY'
import sys
texte = open(sys.argv[1]).read()
avant = "    !is_virtual && !tier1_mac\n"
if texte.count(avant) != 1:
    sys.exit("wgpu-hal a changé : la correction du simulateur est à revoir (outils/moteur_ios.sh)")
open(sys.argv[1], "w").write(texte.replace(avant, '    !is_virtual && !tier1_mac && !cfg!(target_abi = "sim")\n'))
PY
batir iphonesimulator aarch64-apple-ios-sim --offline --config "patch.crates-io.wgpu-hal.path=\"$travail/wgpu-hal\""
ls -la "$sortie"/*/libarteon_ios.a
