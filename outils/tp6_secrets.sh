#!/usr/bin/env bash
# =====================================================================
#  TP 6, etape 1 -- chercher ce qui a fui, et le prouver -> livrables/S6/secrets.txt
#  Auteur : Oussama SEDJARI
#  Usage (racine du depot, image portail:1.0 construite, minikube demarre) :
#     outils/tp6_secrets.sh
# =====================================================================
set -uo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash : pas de conversion des chemins
cd "$(dirname "$0")/.."
mkdir -p livrables/S6; F="livrables/S6/secrets.txt"
echo "TP 6 -- recherche de secrets ($(date '+%F %T'), commit $(git rev-parse --short HEAD 2>/dev/null))" > "$F"
trace() { { echo "\$ $*"; out=$(bash -c "$*" 2>&1); echo "${out:-(aucun resultat)}"; echo; } | tee -a "$F"; }

echo -e "\n--- 1. Dans TOUT l'historique du depot ---" | tee -a "$F"
trace "git log -p | grep -iE 'password|secret|token|mdp' | head -20"
echo "Remarque : les lignes qui sortent ici doivent etre des NOMS (POSTGRES_PASSWORD_FILE," | tee -a "$F"
echo "secrets.GITHUB_TOKEN, mdp_base...) et jamais une VALEUR." | tee -a "$F"

echo -e "\n--- 2. Dans les couches de l'image ---" | tee -a "$F"
trace "docker history --no-trunc portail:1.0 | grep -iE 'password|secret|mdp'"
trace "docker run --rm portail:1.0 sh -c 'ls -la /app | grep -iE \"env|mdp|secret\"'"

echo -e "\n--- 3. Dans les fichiers actuels ---" | tee -a "$F"
trace "grep -rIn --exclude-dir=.git --exclude-dir=venv --exclude-dir=livrables -iE 'password *=|secret *=' ."
trace "git check-ignore -v .env mdp_base.txt"
trace "git ls-files | grep -E '^\\.env|mdp_base' "

echo -e "\n--- 4. Le Secret Kubernetes : cree, jamais versionne ---" | tee -a "$F"
kubectl delete secret portail-base > /dev/null 2>&1
trace "kubectl create secret generic portail-base --from-literal=mot_de_passe='UnNouveauMdp2026'"
trace "kubectl get secret portail-base -o yaml | grep -A1 '^data:'"
trace "kubectl get secret portail-base -o jsonpath='{.data.mot_de_passe}' | base64 -d; echo"
echo "=> base64 n'est PAS du chiffrement : quiconque a 'get secret' lit le mot de passe." | tee -a "$F"
