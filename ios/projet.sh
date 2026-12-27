#!/usr/bin/env bash
# Le projet Xcode : avec le nouveau moteur (crates/arteon-ios) si sa bibliothèque est là, sinon sans.
#
#   ios/projet.sh <xcodegen> [moteur.tar.gz]
set -euo pipefail
cd "$(dirname "$0")"
rm -rf Moteur
if [ -s "${2:-}" ]; then tar -xzf "$2"; fi
if [ -s Moteur/iphoneos/libarteon_ios.a ] && [ -s Moteur/iphonesimulator/libarteon_ios.a ]; then
  echo "✓ avec le nouveau moteur"
  "$1" generate --spec project-moteur.yml
else
  echo "::warning::l'application se compile sans le nouveau moteur"
  "$1" generate --spec project.yml
fi
