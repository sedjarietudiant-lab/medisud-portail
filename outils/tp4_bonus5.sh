#!/usr/bin/env bash
# =====================================================================
#  TP 4 -- bonus 5 : le bon dimensionnement (ab a 3 puis 10 copies)
#  Auteur : Oussama SEDJARI
#  ab tourne DANS le cluster (image httpd, qui contient ab), pour ne pas
#  dependre du tunnel minikube sous Windows.
#  Usage : bash outils/tp4_bonus5.sh   -> livrables/S4/bonus5.txt
# =====================================================================
set -uo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/.."
F="livrables/S4/bonus5.txt"; mkdir -p livrables/S4
echo "TP 4 -- bonus 5 ($(date '+%F %T'))" > "$F"
mesure() {
  echo -e "\n--- $1 copies ---" | tee -a "$F"
  kubectl scale deployment/portail --replicas="$1" > /dev/null
  kubectl rollout status deployment/portail --timeout=180s > /dev/null
  sleep 5
  kubectl run ab --rm -i --restart=Never --image=httpd:2.4-alpine --quiet -- \
      ab -n 3000 -c 30 http://portail/ 2>&1 \
    | grep -E "Requests per second|Time per request:.*\(mean\)|Failed requests|Complete requests" | tee -a "$F"
}
mesure 3
mesure 10
kubectl scale deployment/portail --replicas=3 > /dev/null
echo "Termine : $F"
