#!/usr/bin/env bash
# =====================================================================
#  TP 5, etape 5 -- prouve que l'image publiee par le pipeline fonctionne
#  -> livrables/S5/pull.txt          Auteur : Oussama SEDJARI
#  Usage : outils/tp5_pull.sh [sha]     (defaut : le dernier commit de main)
# =====================================================================
set -uo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash : pas de conversion des chemins
cd "$(dirname "$0")/.."
mkdir -p livrables/S5; F="livrables/S5/pull.txt"
git fetch -q origin main
SHA="${1:-$(git rev-parse origin/main)}"
# owner/depot lu dans l'adresse du depot (pas besoin de gh), en minuscules
DEPOT=$(git remote get-url origin | sed -E 's#.*github.com[:/]##; s#\.git$##' | tr '[:upper:]' '[:lower:]')
IMAGE="ghcr.io/$DEPOT:$SHA"
trace() { { echo "\$ $*"; bash -c "$*" 2>&1; echo; } | tee -a "$F"; }
echo "TP 5 -- image tiree par son sha ($(date '+%F %T'))" > "$F"
docker rm -f ci > /dev/null 2>&1
trace "docker pull $IMAGE"
trace "docker run -d --rm --name ci -p 8090:8000 -e INSTANCE=ci $IMAGE"
sleep 4
trace "curl -si http://localhost:8090/sante"
trace "docker inspect --format '{{.Config.Image}}  cree le {{.Created}}' $IMAGE"
docker rm -f ci > /dev/null 2>&1
echo "Durees des executions (a reporter dans durees.txt) :" | tee -a "$F"
if command -v gh > /dev/null; then gh run list --workflow CI --limit 10 | tee -a "$F"
else echo "(gh absent : voir l'onglet Actions du depot)" | tee -a "$F"; fi
