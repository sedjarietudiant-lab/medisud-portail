#!/usr/bin/env bash
# =====================================================================
#  TP 4 -- les pistes bonus, une par une (a lancer APRES tp4_mesures.sh)
#  Auteur : Oussama SEDJARI
#  Usage : outils/tp4_bonus.sh   -> livrables/S4/bonus.txt
# =====================================================================
set -uo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash : pas de conversion des chemins
cd "$(dirname "$0")/.."
F="livrables/S4/bonus.txt"; mkdir -p livrables/S4
echo "TP 4 -- pistes bonus ($(date '+%F %T'))" > "$F"
trace() { local f="$1"; shift; { echo "\$ $*"; bash -c "$*" 2>&1; echo; } | tee -a "$f"; }

echo -e "\n=== Bonus 1 : l'etiquette fautive (selector app: portal) ===\n" | tee -a "$F"
sed 's/app: portail                    # LE SEUL/app: portal                     # LE SEUL/' k8s/service.yaml > livrables/S4/service-faux.yaml
trace "$F" "grep -A1 'selector:' livrables/S4/service-faux.yaml"
trace "$F" "kubectl apply -f livrables/S4/service-faux.yaml"
sleep 3
trace "$F" "kubectl get endpoints portail"
trace "$F" "kubectl describe service portail | grep -iE 'selector|endpoints'"
trace "$F" "kubectl get events --field-selector involvedObject.name=portail --sort-by=.lastTimestamp | tail -5"
trace "$F" "kubectl apply -f k8s/service.yaml"

echo -e "\n=== Bonus 2 : la limite memoire a 32Mi ===\n" | tee -a "$F"
trace "$F" "kubectl set resources deployment/portail --limits=memory=32Mi --requests=memory=32Mi"
sleep 45
trace "$F" "kubectl get pods"
P=$(kubectl get pods -l app=portail --sort-by=.metadata.creationTimestamp -o jsonpath='{.items[-1:].metadata.name}')
trace "$F" "kubectl describe pod $P | grep -A6 -E 'State:|Last State:'"
trace "$F" "kubectl logs $P --previous | tail -5"
trace "$F" "kubectl rollout undo deployment/portail"
kubectl rollout status deployment/portail --timeout=120s

echo -e "\n=== Bonus 3 : deploiement progressif 1.0 -> 1.1 -> undo ===\n" | tee -a "$F"
cp templates/index.html livrables/S4/index.html.sauve
sed -i.bak 's#<h1>Portail de rendez-vous</h1>#<h1>Portail de rendez-vous (v1.1)</h1>#' templates/index.html
docker build -q -t portail:1.1 . > /dev/null
cp livrables/S4/index.html.sauve templates/index.html; rm -f templates/index.html.bak
minikube image load portail:1.1
# Sous Windows (pilote docker), "minikube service --url" ne rend pas la main :
# la boucle tourne donc DANS le noeud minikube, sur l'adresse interne du Service.
CIP=$(kubectl get service portail -o jsonpath='{.spec.clusterIP}')
minikube ssh "for i in \$(seq 1 150); do echo \$(date +%T.%3N) \$(curl -s -m 2 -o /dev/null -w '%{http_code}' http://$CIP/sante); sleep 0.2; done" > livrables/S4/boucle-maj.txt 2>/dev/null &
B=$!
sleep 3
trace "$F" "kubectl set image deployment/portail portail=portail:1.1"
trace "$F" "kubectl rollout status deployment/portail --timeout=120s"
trace "$F" "minikube ssh \"curl -s http://$CIP/\" | grep -o 'Portail de rendez-vous[^<]*'"
wait $B
echo "Requetes pendant la mise a jour : $(wc -l < livrables/S4/boucle-maj.txt), en erreur : $(awk '$2!="200"' livrables/S4/boucle-maj.txt | wc -l)" | tee -a "$F"
trace "$F" "kubectl rollout history deployment/portail"
trace "$F" "kubectl rollout undo deployment/portail"
trace "$F" "kubectl rollout status deployment/portail --timeout=120s"

echo -e "\n=== Bonus 4 : le pod orphelin ===\n" | tee -a "$F"
trace "$F" "kubectl run essai --image=portail:1.0 --image-pull-policy=IfNotPresent"
sleep 5
trace "$F" "kubectl get pod essai -o jsonpath='{.metadata.ownerReferences}'; echo '(vide = aucun proprietaire)'"
trace "$F" "kubectl delete pod essai"
sleep 3
trace "$F" "kubectl get pods"

echo "Termine : $F"
