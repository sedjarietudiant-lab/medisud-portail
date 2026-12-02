#!/usr/bin/env bash
# =====================================================================
#  TP 4 -- deploie le Portail dans minikube, le casse, le met a l'echelle,
#  et ecrit les fichiers du livrable.
#  Auteur : Oussama SEDJARI
#
#  Prerequis : minikube demarre (minikube start), kubectl, Docker.
#  Usage (depuis la racine du projet) :
#     outils/tp4_mesures.sh
#  Resultats dans livrables/S4/ :
#     etat.txt  repartition.txt  resilience.txt  echelle.txt  boucle.txt
#
#  Une boucle de requetes (5 par seconde) tourne en arriere-plan pendant tout
#  le script, exactement comme le terminal "a laisser ouvert" de l'enonce.
# =====================================================================
set -uo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash : pas de conversion des chemins
cd "$(dirname "$0")/.."
S="livrables/S4"; mkdir -p "$S"
BOUCLE="$S/boucle.txt"

trace() {  # trace <fichier> <commande...>
  local f="$1"; shift
  { echo "\$ $*"; bash -c "$*" 2>&1; echo; } | tee -a "$f"
}
maintenant() { date +%s.%N; }
ecart() { awk -v a="$1" -v b="$2" 'BEGIN { printf "%.1f", b - a }'; }
lignes() { wc -l < "$BOUCLE" | tr -d ' '; }
extrait() {  # extrait <debut> <fin> : les lignes de la boucle entre deux reperes
  sed -n "${1},${2}p" "$BOUCLE"
}
erreurs() {  # erreurs <debut> <fin> : nombre de reponses differentes de 200
  extrait "$1" "$2" | awk '$2 != "200"' | wc -l | tr -d ' '
}

# ---------------------------------------------------------------------
echo "== Etape 1 : cluster et image"
# ---------------------------------------------------------------------
F="$S/cluster.txt"; : > "$F"
trace "$F" "minikube status"
trace "$F" "kubectl get nodes"
docker build -q -t portail:1.0 . > /dev/null
trace "$F" "minikube image load portail:1.0"
trace "$F" "minikube image ls | grep portail"

# ---------------------------------------------------------------------
echo "== Etapes 2 et 3 : Deployment et Service"
# ---------------------------------------------------------------------
kubectl apply -f k8s/deployment.yaml -f k8s/service.yaml
kubectl rollout status deployment/portail --timeout=120s

F="$S/etat.txt"; : > "$F"
trace "$F" "kubectl get pods,svc,endpoints -o wide"

# L'URL du service. Avec le pilote Docker sous Windows/macOS, la commande garde
# un tunnel ouvert : on la lance en arriere-plan et on lit sa premiere ligne.
if [ -z "${URL:-}" ]; then
  minikube service portail --url > /tmp/minikube-url.txt 2>/dev/null &
  TUNNEL=$!
  for _ in $(seq 1 30); do
    URL=$(grep -m1 -o 'http://[0-9.:]*' /tmp/minikube-url.txt 2>/dev/null) && [ -n "$URL" ] && break
    sleep 1
  done
fi
echo "URL du service : $URL"

F="$S/repartition.txt"
{ echo "Service : $URL"; echo
  echo "\$ for i in \$(seq 1 12); do curl -s \$URL/sante | grep -o 'portail-[a-z0-9-]*'; done"; } > "$F"
for i in $(seq 1 12); do curl -s "$URL/sante" | grep -o 'portail-[a-z0-9-]*'; done | tee -a "$F"
{ echo; echo "Repartition :"; grep -o 'portail-[a-z0-9-]*' "$F" | sort | uniq -c; } | tee -a "$F"

# La boucle de fond : horodatage + code HTTP, 5 fois par seconde.
: > "$BOUCLE"
(
  while true; do
    printf '%s %s\n' "$(date +%T.%3N)" \
      "$(curl -s -m 2 -o /dev/null -w '%{http_code}' "$URL/sante")"
    sleep 0.2
  done >> "$BOUCLE"
) &
PID_BOUCLE=$!
arreter() { kill "$PID_BOUCLE" 2>/dev/null; [ -n "${TUNNEL:-}" ] && kill "$TUNNEL" 2>/dev/null; }
trap arreter EXIT
sleep 10      # des lignes "normales" AVANT l'evenement

# ---------------------------------------------------------------------
echo "== Etape 4 : resilience"
# ---------------------------------------------------------------------
F="$S/resilience.txt"; echo "TP 4 -- suppression d'un pod ($(date '+%F %T'))" > "$F"; echo >> "$F"
trace "$F" "kubectl get pods -o wide"
VICTIME=$(kubectl get pods -l app=portail -o jsonpath='{.items[0].metadata.name}')
L0=$(lignes); T0=$(maintenant)
trace "$F" "kubectl delete pod $VICTIME"
kubectl rollout status deployment/portail --timeout=120s > /dev/null
T1=$(maintenant)
sleep 5; L1=$(lignes)
trace "$F" "kubectl get pods -o wide"
{
  echo "Pod supprime : $VICTIME"
  echo "Retour a 3 pods prets en $(ecart "$T0" "$T1") s"
  echo "Requetes de la boucle sur l'evenement : $((L1 - L0 + 1)), dont en erreur : $(erreurs "$L0" "$L1")"
  echo
  echo "--- extrait de boucle.txt (lignes $L0 a $L1) ---"
  extrait "$L0" "$L1"
} | tee -a "$F"

# ---------------------------------------------------------------------
echo "== Etape 5 : mise a l'echelle 3 -> 10 -> 2"
# ---------------------------------------------------------------------
F="$S/echelle.txt"; echo "TP 4 -- mise a l'echelle ($(date '+%F %T'))" > "$F"; echo >> "$F"
nb_endpoints() { kubectl get endpoints portail -o jsonpath='{.subsets[*].addresses[*].ip}' 2>/dev/null | wc -w | tr -d ' '; }

echo "===== MONTEE 3 -> 10 =====" | tee -a "$F"
L0=$(lignes); T0=$(maintenant)
trace "$F" "kubectl scale deployment/portail --replicas=10"
kubectl rollout status deployment/portail --timeout=180s 2>&1 | tee -a "$F"
T1=$(maintenant)
trace "$F" "kubectl get pods -o wide"
trace "$F" "kubectl get endpoints portail"
L1=$(lignes)
{
  echo "10 pods prets en $(ecart "$T0" "$T1") s"
  echo "Adresses dans les endpoints : $(nb_endpoints)"
  echo "Requetes pendant la montee : $((L1 - L0 + 1)), dont en erreur : $(erreurs "$L0" "$L1")"
  echo
} | tee -a "$F"

echo "===== DESCENTE 10 -> 2 =====" | tee -a "$F"
L0=$(lignes); T0=$(maintenant)
trace "$F" "kubectl scale deployment/portail --replicas=2"
# On suit les endpoints pendant 15 s : on les voit se vider des pods supprimes.
for _ in $(seq 1 15); do
  echo "$(date +%T)  endpoints=$(nb_endpoints)  pods=$(kubectl get pods -l app=portail --no-headers 2>/dev/null | wc -l | tr -d ' ')" | tee -a "$F"
  sleep 1
done
T1=$(maintenant); L1=$(lignes)
trace "$F" "kubectl get pods -o wide"
trace "$F" "kubectl get endpoints portail"
{
  echo "Descente observee pendant $(ecart "$T0" "$T1") s"
  echo "Requetes pendant la descente : $((L1 - L0 + 1)), dont en erreur : $(erreurs "$L0" "$L1")"
  echo
  echo "--- extrait de boucle.txt pendant la descente ---"
  extrait "$L0" "$L1"
} | tee -a "$F"

kubectl scale deployment/portail --replicas=3 > /dev/null
echo
echo "Termine. Fichiers dans $S :"; ls -l "$S"
