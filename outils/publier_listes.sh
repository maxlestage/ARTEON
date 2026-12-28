#!/usr/bin/env bash
# Publie des listes d'œuvres dans la branche « listes » : un seul commit, remplacé à chaque fois.
# Plusieurs passages y écrivent (listes.yml, rijksmuseum.yml, met.yml, yale.yml) : chacun ne remplace que ses dossiers,
# et recommence si la branche a bougé entre-temps.
#
#   publier_listes.sh <dossier> rijks      seulement rijks/ et _rijks/
#   publier_listes.sh <dossier> met        seulement met-ouvert/ et _met/
#   publier_listes.sh <dossier> yale       seulement yale-ouvert/ et _yale/
#   publier_listes.sh <dossier> wikidata   tout, sauf ceux-là
#
# DEPOT : l'adresse du dépôt ; GH_TOKEN : le jeton de GitHub Actions.
set -euo pipefail
source=$(cd "$1" && pwd)
part=$2
depot=${DEPOT:-https://github.com/$GITHUB_REPOSITORY.git}
entete=()
if [ -n "${GH_TOKEN:-}" ]; then
  entete=(-c "http.extraheader=AUTHORIZATION: basic $(printf 'x-access-token:%s' "$GH_TOKEN" | base64 -w0)")
fi
case $part in
  rijks) test -f "$source/rijks/0.json" || exit 0 ;;
  met) test -f "$source/met-ouvert/etat.json" || exit 0 ;;
  yale) test -f "$source/yale-ouvert/etat.json" || exit 0 ;;
  wikidata) test -f "$source/etat.json" || exit 0 ;;
  *) echo "part inconnue : $part" >&2; exit 2 ;;
esac

for essai in 1 2 3 4 5; do
  travail=$(mktemp -d)
  cd "$travail"
  git init -q -b travail
  avant=""
  if [ -n "$(git "${entete[@]}" ls-remote "$depot" refs/heads/listes)" ]; then
    git "${entete[@]}" fetch -q --depth 1 "$depot" listes
    avant=$(git rev-parse FETCH_HEAD)
    git archive FETCH_HEAD | tar -x
  fi
  case $part in
    rijks)
      rm -rf rijks _rijks
      cp -r "$source/rijks" "$source/_rijks" . ;;
    met)
      rm -rf met-ouvert _met
      cp -r "$source/met-ouvert" "$source/_met" . ;;
    yale)
      rm -rf yale-ouvert _yale
      cp -r "$source/yale-ouvert" "$source/_yale" . ;;
    wikidata)
      autres=(! -name .git ! -name rijks ! -name _rijks ! -name met-ouvert ! -name _met ! -name yale-ouvert ! -name _yale)
      find . -mindepth 1 -maxdepth 1 "${autres[@]}" -exec rm -rf {} +
      find "$source" -mindepth 1 -maxdepth 1 "${autres[@]}" ! -name '*.neuf' -exec cp -r {} . \; ;;
  esac
  git add -A
  git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
    commit -qm "Les listes du $(date +%F)"
  if git "${entete[@]}" push -q --force-with-lease="refs/heads/listes:$avant" "$depot" HEAD:refs/heads/listes; then
    rm -rf "$travail"
    exit 0
  fi
  cd /
  rm -rf "$travail"
  sleep $((essai * 5))
done
echo "::error::La branche « listes » n'a pas pu être publiée"
exit 1
