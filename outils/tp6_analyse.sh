#!/usr/bin/env bash
# =====================================================================
#  TP 6, etape 3 -- trivy en local, et le tableau avant / apres
#  -> livrables/S6/analyse.txt
#  Auteur : Oussama SEDJARI
#  "Avant" = image de base complete python:3.12 ; "Apres" = python:3.12-slim.
#  trivy : installe (trivy) ou, a defaut, lance par son image Docker.
# =====================================================================
set -uo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash : pas de conversion des chemins
cd "$(dirname "$0")/.."
mkdir -p livrables/S6; F="livrables/S6/analyse.txt"
if command -v trivy > /dev/null; then TRIVY="trivy"
else TRIVY="docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v $HOME/.cache/trivy:/root/.cache/ aquasec/trivy:0.69.3"; fi
echo "TP 6 -- analyse d'image ($(date '+%F %T'))  trivy : $($TRIVY --version 2>/dev/null | head -1)" > "$F"

docker build -q -t portail:1.0 . > /dev/null
docker build -q --build-arg BASE=python:3.12 -t portail:avant . > /dev/null

echo -e "\n===== 3.1 Rapport complet (extrait : le resume) =====\n" | tee -a "$F"
$TRIVY image portail:1.0 2>/dev/null | tee /tmp/trivy-complet.txt | grep -E '^(Total|portail|Python|python)' | tee -a "$F"
echo -e "\n(rapport complet : $(wc -l < /tmp/trivy-complet.txt) lignes, copie dans livrables/S6/trivy-complet.txt)" | tee -a "$F"
cp /tmp/trivy-complet.txt livrables/S6/trivy-complet.txt

echo -e "\n===== 3.1 Les ACTIONS : HIGH,CRITICAL avec correctif =====\n" | tee -a "$F"
echo "\$ trivy image --severity HIGH,CRITICAL --ignore-unfixed portail:1.0" | tee -a "$F"
$TRIVY image --severity HIGH,CRITICAL --ignore-unfixed portail:1.0 2>/dev/null | tee -a "$F"

mesure() {  # mesure <image> -> "taille | paquets | vulnerabilites HIGH+"
  local taille paquets vulns
  taille=$(docker image ls "$1" --format '{{.Size}}')
  paquets=$(docker run --rm "$1" sh -c 'dpkg -l 2>/dev/null | wc -l')
  vulns=$($TRIVY image --quiet --severity HIGH,CRITICAL --format json "$1" 2>/dev/null \
          | python3 -c 'import json,sys; d=json.load(sys.stdin); print(sum(len(r.get("Vulnerabilities") or []) for r in d.get("Results",[])))')
  printf '%-8s | %-10s | %-8s | %s\n' "$2" "$taille" "$paquets" "$vulns"
}
echo -e "\n===== 3.4 Tableau avant / apres =====\n" | tee -a "$F"
{
  printf '%-8s | %-10s | %-8s | %s\n' "" "Taille" "Paquets" "Vulnerabilites HIGH+"
  mesure portail:avant "Avant"
  mesure portail:1.0   "Apres"
  echo
  echo "Avant = FROM python:3.12 ; Apres = FROM python:3.12-slim (meme code, memes dependances)."
} | tee -a "$F"
