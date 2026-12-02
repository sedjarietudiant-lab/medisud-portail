#!/usr/bin/env bash
# =====================================================================
#  TP 6, etape 5.2 -- epingle chaque action du pipeline a un COMMIT precis.
#  Auteur : Oussama SEDJARI
#  Prerequis : gh connecte (gh auth status).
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
  # La commande de l'enonce ; si l'etiquette est "annotee", elle pointe vers un
  # objet tag, qu'il faut suivre jusqu'au commit.
  read -r type sha < <(gh api "repos/$depot/git/ref/tags/$tag" --jq '.object.type + " " + .object.sha')
  if [ "$type" = "tag" ]; then
    sha=$(gh api "repos/$depot/git/tags/$sha" --jq .object.sha)
  fi
  echo "$depot@$tag -> $sha"
  sed -i.bak "s#uses: $depot@$tag\$#uses: $depot@$sha  \# $tag#" "$CI"
done
rm -f "$CI.bak"
echo
echo "Avant/apres :"
diff "$CI.avant-epinglage" "$CI" || true
