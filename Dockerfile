# =====================================================================
#  Dockerfile du Portail MediSud  (TP 3, repris tel quel aux TP 4 a 6)
#  Auteur : Oussama SEDJARI
#
#  Construire :  docker build -t portail:1.0 .
#  Lancer     :  docker run -d --name portail -p 8080:8000 -e INSTANCE=portail-a portail:1.0
#
#  L'ordre des lignes va du PLUS STABLE au PLUS CHANGEANT : chaque instruction
#  produit une couche, et Docker reutilise une couche tant que rien de ce qui la
#  precede n'a change. Le code change a chaque commit, les dependances presque
#  jamais : elles passent donc AVANT le code.
# =====================================================================

# Image de base VERSIONNEE (jamais :latest) et "slim" : Debian minimale + Python.
# ARG permet au TP 6 de mesurer l'image complete (python:3.12) sans dupliquer
# le fichier : docker build --build-arg BASE=python:3.12 -t portail:avant .
ARG BASE=python:3.12-slim
FROM ${BASE}

# Correctifs de securite Debian publies APRES la construction de l'image de base
# (TP 6 : trivy a bloque la publication sur CVE-2026-124851, libzstd1, HIGH,
# corrigee en 1.5.7+dfsg-1+deb13u1). Dependabot propose la nouvelle image de base
# quand elle sort ; cette ligne couvre l'intervalle.
# hadolint ignore=DL3005
RUN apt-get update && apt-get upgrade -y --no-install-recommends \
 && rm -rf /var/lib/apt/lists/*

# Pas de fichiers .pyc ecrits dans l'image, et des journaux non bufferises
# (sinon docker logs affiche les lignes avec du retard).
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

# Un compte NON PRIVILEGIE, cree tot : cette couche ne change jamais.
# --no-log-init : evite un fichier lastlog enorme avec un UID eleve (hadolint DL3046).
RUN useradd --no-log-init --create-home --uid 10001 portail
WORKDIR /app

# 1) Les dependances D'ABORD. Tant que requirements.txt ne change pas, la couche
#    "pip install" (la plus longue, ~30 s) est reprise du cache en 0 s.
#    --no-cache-dir : le cache de pip ne sert a rien dans une image, il la grossit.
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# 2) Le code ENSUITE : c'est la seule couche reconstruite quand portail.py change.
#    --chown : les fichiers appartiennent a portail, sans RUN chown (qui
#    dupliquerait toute la couche). Le .dockerignore exclut .git, .env, tests...
COPY --chown=portail:portail . .

# A partir d'ici, tout tourne sans les droits root.
USER portail

# Documentation : l'application ecoute sur 8000 (la publication se fait au run).
EXPOSE 8000

# Sonde Docker : /vivant ne teste que le processus (aucune dependance).
# Pas de curl dans l'image slim : Python suffit.
HEALTHCHECK --interval=10s --timeout=3s --retries=3 \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/vivant', timeout=2)"]

# Un seul processus, au premier plan (forme exec = gunicorn est le PID 1 et
# recoit bien le SIGTERM de docker stop). 0.0.0.0 et non 127.0.0.1 : sinon
# "docker run -p" ne joint pas l'application.
# AUCUN secret ici : pas d'ENV mot de passe, pas de COPY d'un fichier secret.
CMD ["gunicorn", "--bind", "0.0.0.0:8000", "--workers", "2", "portail:app"]
