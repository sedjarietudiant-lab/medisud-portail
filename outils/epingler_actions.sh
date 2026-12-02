#!/usr/bin/env bash
# =====================================================================
#  TP 6, etape 5.2 -- epingle chaque action du pipeline a un COMMIT precis.
#  Auteur : Oussama SEDJARI
#  Prerequis : git (aucun compte necessaire : git ls-remote lit les etiquettes).
#  Usage : outils/epingler_actions.sh [.github/workflows/ci.yml]
#
#  "uses: actions/checkout@v4" devient "uses: actions/checkout@<sha40> # v4".
#  Une etiquette (v4) peut etre deplacee par le proprietaire de l'action, ou par
#  quelqu'un qui lui a vole son acces ; un sha de commit, non.
# =====================================================================
set -euo pipefail
CI="${1:-.github/workflows/ci.yml}"
cp "$CI" "$CI.avant-epinglage"

grep -oE 'uses: [A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+@[A-Za-z0-9_.-]+' "$CI" | sort -u | while read -r _ ref; do
  depot="${ref%@*}"; tag="${ref#*@}"
  [[ "$tag" =~ ^[0-9a-f]{40}$ ]] && continue            # deja epingle
  # L'enonce utilise "gh api repos/<depot>/git/ref/tags/<tag>". Piege : si
  # l'etiquette est ANNOTEE, cette reponse donne le sha de l'objet tag, pas du
  # commit. git ls-remote donne les deux : la ligne "<tag>^{}" (etiquette
  # "pelee") est le commit vise ; sans elle, l'etiquette est legere et pointe
  # directement sur le commit.
  refs=$(git ls-remote --tags "https://github.com/$depot" "refs/tags/$tag" "refs/tags/$tag^{}")
  sha=$(echo "$refs" | awk '/\^\{\}$/ {print $1}')
  [ -n "$sha" ] || sha=$(echo "$refs" | awk 'NR==1 {print $1}')
  [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || { echo "ERREUR : etiquette $depot@$tag introuvable" >&2; exit 1; }
  echo "$depot@$tag -> $sha"
  sed -i.bak "s#uses: $depot@$tag\$#uses: $depot@$sha  \# $tag#" "$CI"
done
rm -f "$CI.bak"
echo
echo "Avant/apres :"
diff "$CI.avant-epinglage" "$CI" || true
