# Portail de rendez-vous — MédiSud

Oussama SEDJARI — module *DevOps, conteneurisation et chaîne de déploiement* (B4)

---

## 1. À quoi sert ce service

Les patients des quatre sites de MédiSud (Montpellier, Marseille, Toulouse, Perpignan) y prennent leurs rendez-vous de consultation ; s'il tombe, ce sont les standards téléphoniques des quatre sites qui prennent le relais et saturent.

| Composant | Technologie | Port |
|---|---|---|
| `portail` | Python 3.12 / Flask, servi par gunicorn | 8000 |
| `base` | PostgreSQL 16 | 5432 |
| `cache` | Redis 7 (facultatif) | 6379 |

`/vivant` = sonde de vivacité (ne teste rien d'autre que le processus), `/sante` = sonde de disponibilité (teste la base, **503** si elle ne répond pas).

---

## 2. Lancer en local

```bash
cp .env.exemple .env && openssl rand -base64 18 > mdp_base.txt   # une seule fois
docker compose up -d --build                                    # http://localhost:8080
```

Sans Docker, en mode démonstration (SQLite, aucune dépendance) : `outils/demo_locale.sh`.
Les tests : `pip install -r requirements.txt -r requirements-dev.txt && pytest -q`.

---

## 3. Déployer

On ne déploie **pas à la main**. Un `git push` (ou une fusion) sur `main` déclenche le pipeline :

```
secrets (gitleaks) → tests (ruff + pytest) → image : construire → analyser (trivy) → publier (ghcr.io) → déploiement (minikube)
```

| Qui | A le droit de |
|---|---|
| Tout contributeur | ouvrir une pull request ; le pipeline tourne dessus, sans publier ni déployer |
| Mainteneur | fusionner sur `main`, **seulement** si les jobs `secrets` et `tests` sont verts (branche protégée) |
| Le runner auto-hébergé | exécuter `kubectl set image` + `kubectl rollout status` — personne ne tape ces commandes. Installé dans `E:\actions-runner`, lancé par `run.cmd` sans droits administrateur |
| Contributeur extérieur | rien sans mon accord : *Settings → Actions → General → Require approval for all external contributors* (le dépôt est public et le runner tourne sur mon poste) |

Premier déploiement du cluster (une fois) :

```bash
minikube start
kubectl apply -f k8s/deployment.yaml -f k8s/service.yaml
# L'image ghcr.io/sedjarietudiant-lab/medisud-portail est PUBLIQUE (dépôt public) :
# aucun secret n'est nécessaire pour la tirer. Avec une image privée, il faudrait
# un secret docker-registry « ghcr » et l'ajouter aux imagePullSecrets du compte default.
```

Revenir en arrière : `kubectl rollout undo deployment/portail`.

---

## 4. Configuration

Tout passe par des variables d'environnement ; modèle sans valeur : `.env.exemple`.

| Variable | Rôle |
|---|---|
| `INSTANCE` | nom renvoyé dans chaque réponse (nom du pod sous Kubernetes) |
| `DATABASE_URL` | PostgreSQL, **sans mot de passe**. Absente → SQLite local (démonstration) |
| `DATABASE_MOT_DE_PASSE_FICHIER` | fichier qui contient le mot de passe (défaut `/run/secrets/mdp_base`) |
| `REDIS_URL` | cache des créneaux, facultatif |

**Où sont les secrets, et comment les remplacer**

| Contexte | Où | Remplacer |
|---|---|---|
| Dépôt | **nulle part** : `.env` et `mdp_base.txt` sont dans `.gitignore` | — |
| Image | **nulle part** : ni `ENV`, ni `COPY` (`.dockerignore`) | — |
| Compose | `mdp_base.txt`, monté en `/run/secrets/mdp_base` | changer le mot de passe dans PostgreSQL, réécrire le fichier, `docker compose up -d` |
| Kubernetes | Secret `portail-base`, créé par `kubectl create secret`, jamais versionné | `kubectl create secret ... --dry-run=client -o yaml \| kubectl apply -f -` puis `kubectl rollout restart deployment/portail` |
| Pipeline | `${{ secrets.GITHUB_TOKEN }}`, fourni par GitHub, valable le temps du job | rien à faire |

Un secret qui est passé une fois dans l'historique Git est **compromis** : on le révoque et on le change, supprimer le commit ne suffit pas.

---

## 5. Comment l'arrêter

```bash
kubectl scale deployment/portail --replicas=0     # Kubernetes : fermer sans rien supprimer
docker compose stop portail                       # Compose : l'application seule (données intactes)
docker compose down                               # Compose : tout, le volume est CONSERVÉ
```

⚠️ `docker compose down -v` **détruit le volume, donc les rendez-vous**. Ne jamais l'utiliser en dehors d'un essai.
Pour bloquer les déploiements automatiques : *Settings → Actions → Runners* → arrêter le runner (Ctrl-C dans son terminal).

---

## 6. Mes arbitrages

1. **trivy bloque sur `HIGH,CRITICAL` avec `ignore-unfixed`** : une faille sans correctif bloquerait le pipeline sans que je puisse rien y faire ; je préfère bloquer sur ce qui est grave **et** actionnable. Les autres sont relues à la main.
2. **Dependabot en `weekly`** : en `daily`, les pull requests s'accumulent et finissent ignorées ; une fois par semaine se traite en un quart d'heure.
3. **gitleaks en premier** : c'est le contrôle le moins cher (~10 s) et l'erreur la plus grave (un secret publié ne se rattrape pas).
4. **Les pull requests ne publient pas et ne déploient pas** : elles reçoivent un jeton en lecture seule ; seul `main` va dans le registre et dans le cluster.
5. **Image `python:3.12-slim`** : moins de paquets, donc moins de failles à suivre, pour le même code.
6. **`/vivant` ne teste rien, `/sante` teste la base** : une panne de base retire les pods du Service sans les redémarrer en boucle.

### Audit du pipeline

| # | Mesure | Où le vérifier |
|---|---|---|
| 1 | Moindre privilège : `contents: read` pour tout le workflow, `packages: write` sur le seul job `image` | `.github/workflows/ci.yml`, bloc `permissions` |
| 2 | Actions épinglées à un sha de commit, maintenues par Dependabot | `uses: …@<sha> # vX` dans `ci.yml` |
| 3 | `main` protégée : pull request obligatoire, `secrets` et `tests` verts requis | *Settings → Branches* |
| 4 | Aucun secret dans le dépôt ni l'image, contrôlé à chaque push par gitleaks | job `secrets`, `livrables/S6/secrets.txt` |

---

## Arborescence

```
portail.py base.py cache.py paniers.py   l'application
templates/ static/                       la page
tests/                                   la suite pytest (exécutée par le pipeline)
Dockerfile .dockerignore compose.yaml    conteneurisation (TP 3)
k8s/                                     Deployment et Service (TP 4)
.github/workflows/ci.yml                 le pipeline (TP 5 et 6)
.github/dependabot.yml                   mises à jour automatiques (TP 6)
outils/                                  scripts de mesure de chaque TP
```
