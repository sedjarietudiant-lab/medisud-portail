#!/usr/bin/env bash
# =====================================================================
#  TP 3 -- rejoue les mesures et ecrit les fichiers du livrable
#  Auteur : Oussama SEDJARI
#
#  Usage (depuis la racine du projet, Docker demarre) :
#     outils/tp3_mesures.sh            # etapes 1 a 4
#     outils/tp3_mesures.sh --bonus    # + pistes bonus 1, 2 et 3
#
#  Resultats dans livrables/S3/ :
#     cache.txt  persistance.txt  compose-ps.txt  history.txt  (+ bonus.txt)
#  Les commandes sont recopiees avant leur sortie ("$ commande"), pour que les
#  fichiers se lisent comme une session de terminal.
# =====================================================================
set -uo pipefail
# Git Bash (Windows) : ne pas convertir les chemins Linux passes a docker
# (sinon -v volume:/var/lib/... devient C:/Program Files/Git/var/lib/...)
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/.."
SORTIE="livrables/S3"
mkdir -p "$SORTIE"

# Lance une commande, l'affiche avec son resultat, et ajoute le tout a un fichier.
trace() {  # trace <fichier> <commande...>
  local f="$1"; shift
  { echo "\$ $*"; bash -c "$*" 2>&1; echo; } | tee -a "$f"
}
duree() {  # duree <commande...> -> affiche la duree en secondes
  local t0 t1; t0=$(date +%s.%N)
  bash -c "$*" > /dev/null 2>&1
  t1=$(date +%s.%N)
  awk -v a="$t0" -v b="$t1" 'BEGIN { printf "%.1f", b - a }'
}
attendre_pg() {  # attendre que PostgreSQL accepte les connexions TCP
  for _ in $(seq 1 60); do
    docker exec base pg_isready -h 127.0.0.1 -U portail > /dev/null 2>&1 && return 0
    sleep 1
  done
  echo "PostgreSQL ne repond pas" >&2; return 1
}

cp portail.py /tmp/portail.py.sauve
restaurer() { cp /tmp/portail.py.sauve portail.py; }
trap restaurer EXIT

# ---------------------------------------------------------------------
echo "== Etape 1 : effet du cache de construction"
# ---------------------------------------------------------------------
F="$SORTIE/cache.txt"
{
  echo "TP 3 -- effet du cache de construction ($(date '+%F %T'), $(docker --version))"
  echo
} > "$F"

D0=$(duree docker build --no-cache -t portail:1.0 .)
echo "# modification ordre $(date +%s)" >> portail.py
D1=$(duree docker build -t portail:1.0 .)

# Ordre INVERSE : le code est copie AVANT pip install.
awk '/^COPY requirements.txt/ {next}
     /^COPY --chown=portail:portail \. \./ {next}
     /^RUN pip install/ {print "COPY --chown=portail:portail . ."; print; next}
     {print}' Dockerfile > Dockerfile.inverse
D2=$(duree docker build -f Dockerfile.inverse -t portail:inverse .)
echo "# modification inverse 1 $(date +%s)" >> portail.py
D3=$(duree docker build -f Dockerfile.inverse -t portail:inverse .)
echo "# modification inverse 2 $(date +%s)" >> portail.py
D4=$(duree docker build -f Dockerfile.inverse -t portail:inverse .)
restaurer
docker build -q -t portail:1.0 . > /dev/null      # on remet l'image dans l'ordre correct

{
  echo "Construction initiale, sans cache (--no-cache)          : ${D0} s"
  echo
  echo "ORDRE CORRECT (requirements -> pip install -> COPY . .)"
  echo "  apres modification d'une ligne de portail.py           : ${D1} s"
  echo
  echo "ORDRE INVERSE (COPY . . -> pip install)"
  echo "  1re construction                                       : ${D2} s"
  echo "  apres modification de portail.py (1)                   : ${D3} s"
  echo "  apres modification de portail.py (2)                   : ${D4} s"
  echo
  echo "Dockerfile inverse utilise :"
  sed 's/^/  | /' Dockerfile.inverse
  echo
  echo "\$ docker image ls portail"
  docker image ls portail
} | tee -a "$F"
docker image rm portail:inverse > /dev/null 2>&1
mv Dockerfile.inverse livrables/S3/Dockerfile.inverse 2>/dev/null

# ---------------------------------------------------------------------
echo "== Etape 2 : lancer et verifier"
# ---------------------------------------------------------------------
F="$SORTIE/lancement.txt"; : > "$F"
docker rm -f portail > /dev/null 2>&1
trace "$F" "docker run -d --name portail -p 8080:8000 -e INSTANCE=portail-a portail:1.0"
sleep 3
trace "$F" "docker ps --filter name=portail"
trace "$F" "curl -si http://localhost:8080/sante"
trace "$F" "docker logs portail"
trace "$F" "docker exec portail id"
docker rm -f portail > /dev/null 2>&1

# ---------------------------------------------------------------------
echo "== Etape 3 : persistance, sans puis avec volume"
# ---------------------------------------------------------------------
F="$SORTIE/persistance.txt"
echo "TP 3 -- ce qui survit a docker rm -f ($(date '+%F %T'))" > "$F"
LANCER_BASE='docker run -d --name base -e POSTGRES_PASSWORD=essai -e POSTGRES_USER=portail -e POSTGRES_DB=portail'
docker rm -f base > /dev/null 2>&1
docker volume rm portail-donnees > /dev/null 2>&1

echo -e "\n==================== 1) SANS VOLUME ====================\n" | tee -a "$F"
trace "$F" "$LANCER_BASE postgres:16"
attendre_pg
trace "$F" "docker exec base psql -U portail -c \"CREATE TABLE rdv(id int); INSERT INTO rdv VALUES (1);\""
trace "$F" "docker exec base psql -U portail -c \"SELECT count(*) FROM rdv;\""
trace "$F" "docker rm -f base"
trace "$F" "$LANCER_BASE postgres:16"
attendre_pg
trace "$F" "docker exec base psql -U portail -c \"SELECT count(*) FROM rdv;\""
docker rm -f base > /dev/null 2>&1

echo -e "\n==================== 2) AVEC VOLUME NOMME ====================\n" | tee -a "$F"
trace "$F" "docker volume create portail-donnees"
trace "$F" "$LANCER_BASE -v portail-donnees:/var/lib/postgresql/data postgres:16"
attendre_pg
trace "$F" "docker exec base psql -U portail -c \"CREATE TABLE rdv(id int); INSERT INTO rdv VALUES (1);\""
trace "$F" "docker exec base psql -U portail -c \"SELECT count(*) FROM rdv;\""
trace "$F" "docker rm -f base"
trace "$F" "$LANCER_BASE -v portail-donnees:/var/lib/postgresql/data postgres:16"
attendre_pg
trace "$F" "docker exec base psql -U portail -c \"SELECT count(*) FROM rdv;\""
trace "$F" "docker inspect base --format '{{json .Mounts}}'"
docker rm -f base > /dev/null 2>&1
docker volume rm portail-donnees > /dev/null 2>&1    # Compose recree le sien

# ---------------------------------------------------------------------
echo "== Etape 4 : Compose, sans puis avec la condition d'attente"
# ---------------------------------------------------------------------
[ -f mdp_base.txt ] || { openssl rand -base64 18 > mdp_base.txt; echo "mdp_base.txt cree (hors depot)"; }
F="$SORTIE/compose-ps.txt"
echo "TP 3 -- Compose ($(date '+%F %T'), $(docker compose version))" > "$F"

echo -e "\n========== 1) SANS condition d'attente (depends_on: [base], pas de healthcheck) ==========\n" | tee -a "$F"
docker compose down -v > /dev/null 2>&1
trace "$F" "docker compose -f compose.sans-attente.yaml up -d"
for i in 1 2 3 4 5 6 7 8; do
  printf '%s  /sante -> %s   /rdv -> %s\n' "$(date +%T.%3N)" \
    "$(curl -s -m 2 -o /dev/null -w '%{http_code}' http://localhost:8080/sante)" \
    "$(curl -s -m 2 -o /dev/null -w '%{http_code}' http://localhost:8080/rdv)" | tee -a "$F"
  sleep 1
done
sleep 5
echo "(10 s plus tard, la base est prete :)" | tee -a "$F"
trace "$F" "curl -s -w ' [HTTP %{http_code}]' http://localhost:8080/sante"
trace "$F" "curl -s -w ' [HTTP %{http_code}]' http://localhost:8080/rdv"
trace "$F" "docker compose -f compose.sans-attente.yaml logs portail | grep -iE 'ATTENTION|erreur|error|Booting|Listening' | head -15"
trace "$F" "docker compose -f compose.sans-attente.yaml ps"
docker compose -f compose.sans-attente.yaml down -v > /dev/null 2>&1

echo -e "\n========== 2) AVEC condition: service_healthy ==========\n" | tee -a "$F"
T0=$(date +%s.%N)
trace "$F" "docker compose up -d --wait"
echo "pile prete en $(awk -v a="$T0" -v b="$(date +%s.%N)" 'BEGIN{printf "%.1f", b-a}') s" | tee -a "$F"
trace "$F" "docker compose ps"
trace "$F" "curl -s -w ' [HTTP %{http_code}]' http://localhost:8080/sante"
trace "$F" "curl -s -w ' [HTTP %{http_code}]' http://localhost:8080/rdv"
trace "$F" "docker compose logs portail | grep -iE 'schema|ATTENTION' | head -5"

# ---------------------------------------------------------------------
echo "== history.txt"
# ---------------------------------------------------------------------
F="$SORTIE/history.txt"
{ echo "\$ docker history --no-trunc portail:1.0"; docker history --no-trunc portail:1.0; } > "$F"
{ echo; echo "\$ docker history --no-trunc portail:1.0 | grep -iE 'password|secret|mdp' (doit etre vide)";
  docker history --no-trunc portail:1.0 | grep -iE 'password|secret|mdp' || echo "(aucune ligne)"; } >> "$F"

# ---------------------------------------------------------------------
if [ "${1:-}" = "--bonus" ]; then
  echo "== Bonus"
  F="$SORTIE/bonus.txt"; echo "TP 3 -- pistes bonus ($(date '+%F %T'))" > "$F"

  echo -e "\n--- Bonus 1 : construction a plusieurs etapes ---\n" | tee -a "$F"
  docker build -q -f Dockerfile.multi -t portail:1.0-multi . > /dev/null
  trace "$F" "docker image ls --format 'table {{.Repository}}:{{.Tag}}\t{{.Size}}' | grep -E 'portail:1.0'"
  trace "$F" "docker run --rm portail:1.0 sh -c 'dpkg -l | wc -l'"
  trace "$F" "docker run --rm portail:1.0-multi sh -c 'dpkg -l | wc -l'"

  echo -e "\n--- Bonus 2 : le conteneur qui meurt (CMD echo bonjour) ---\n" | tee -a "$F"
  docker rm -f mort > /dev/null 2>&1
  trace "$F" "docker run -d --name mort portail:1.0 echo bonjour"
  sleep 2
  trace "$F" "docker ps --filter name=mort"
  trace "$F" "docker ps -a --filter name=mort"
  trace "$F" "docker logs mort"
  trace "$F" "docker inspect mort --format 'ExitCode={{.State.ExitCode}} Status={{.State.Status}}'"
  docker rm -f mort > /dev/null 2>&1

  echo -e "\n--- Bonus 3 : sauvegarde du volume ---\n" | tee -a "$F"
  CONT=$(docker compose ps -q base)
  trace "$F" "docker exec $CONT pg_dump -U portail -Fc portail > sauvegarde.dump"
  trace "$F" "ls -l sauvegarde.dump"
  trace "$F" "docker run --rm -i postgres:16 pg_restore --list < sauvegarde.dump | head -20"
fi

echo
echo "Termine. Fichiers produits :"
ls -l "$SORTIE"
echo "La pile Compose tourne encore : docker compose down pour l'arreter."
