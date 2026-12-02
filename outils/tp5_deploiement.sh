#!/usr/bin/env bash
# =====================================================================
#  TP 5, etape 6 -- chronometre "git push -> nouveau texte a l'ecran"
#  -> livrables/S5/deploiement.txt        Auteur : Oussama SEDJARI
#
#  Usage : bash outils/tp5_deploiement.sh "<texte attendu>" [nb max de requetes]
#  (deploiement casse : bash outils/tp5_deploiement.sh "jamais" 360 -> ~3 min)
#  A lancer AVANT le git push : la boucle interroge le Service portail
#  (depuis le noeud minikube) toutes les 0,5 s et note pour chaque requete
#  l'heure, le code HTTP de /sante et si la page affiche le nouveau texte.
#  Elle s'arrete 20 s apres la premiere apparition du texte (max 10 min).
# =====================================================================
set -uo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/.."
TEXTE="${1:-en ligne}"; MAX="${2:-1200}"
mkdir -p livrables/S5
SUF=""; [ "$TEXTE" = "jamais" ] && SUF="-casse"
F="livrables/S5/deploiement$SUF.txt"; B="livrables/S5/boucle-deploiement$SUF.txt"
CIP=$(kubectl get service portail -o jsonpath='{.spec.clusterIP}')
echo "Boucle demarree a $(date '+%F %T') sur http://$CIP (texte attendu : $TEXTE)"
echo "-> faites maintenant le git push (ou dites-le a Claude)."

minikube ssh "vu=0; for i in \$(seq 1 $MAX); do
  t=\$(date +%T.%1N)
  s=\$(curl -s -m 2 -o /dev/null -w '%{http_code}' http://$CIP/sante)
  if curl -s -m 2 http://$CIP/ | grep -q '$TEXTE'; then p=NOUVEAU; vu=\$((vu+1)); else p=ancien; fi
  echo \"\$t sante=\$s page=\$p\"
  [ \$vu -ge 40 ] && break
  sleep 0.5
done" | tr -d '\r' | tee "$B"

{
  echo "TP 5 -- deploiement continu ($(date '+%F %T'))"
  echo "Requetes : $(grep -c sante= "$B")"
  echo "Requetes /sante en erreur (code different de 200) : $(grep -vc 'sante=200' "$B")"
  echo "Premiere apparition du nouveau texte : $(grep -m1 NOUVEAU "$B" | cut -d' ' -f1)"
  echo
  echo "\$ kubectl describe deployment portail | grep Image"
  kubectl describe deployment portail | grep Image
  echo
  echo "\$ kubectl rollout history deployment/portail"
  kubectl rollout history deployment/portail
  echo "\$ kubectl get pods -l app=portail -o wide"
  kubectl get pods -o wide
  echo; echo "\$ kubectl get events --sort-by=.lastTimestamp | tail -8"
  kubectl get events --sort-by=.lastTimestamp | tail -8
} | tee "$F"
