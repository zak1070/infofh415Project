# Script d'Oral — INFO-H-415 (40 minutes, 24 slides)

**Sujet :** Time Series Databases with InfluxDB and TimescaleDB (vs. PostgreSQL 16)
**Équipe & Répartition (~10 min par personne) :**
* **Subgroup A (Theory & InfluxDB) :** **Aymane El Homaidi** (~10 min) & **Wassim Turk** (~10 min)
* **Subgroup B (PostgreSQL, TimescaleDB & Benchmarking) :** **Zakaria M'Hamdi** (~10 min) & **Moncef Ghorafi** (~10 min)

---

## Minutage Global (40 min exactes)

| Bloc | Slides | Durée | Orateur(s) |
| :--- | :---: | :---: | :--- |
| **Introduction & Contexte** | 1 – 3 | 3 min | Aymane |
| **Part 1 — Fondations théoriques & TSDB** | 4 – 8 | 8 min | Wassim (4–6) → Aymane (7–8) |
| **Part 2 — Architectures (InfluxDB / TimescaleDB / PG)** | 9 – 14 | 11 min | Wassim (9–10) → Aymane (11) → Moncef (12) → Zakaria (13–14) |
| **Part 3 — Benchmark, Résultats & Recommandations** | 15 – 22 | 14 min | Moncef (15–18) → Zakaria (19–22) |
| **Perspectives (MobilityDB) & Conclusion** | 23 – 24 | 4 min | Wassim (23) → Aymane (24) |
| **TOTAL** | **24 slides** | **40 min** | **~10 min chacun** |

> **Règle d'or :** 20 slides de contenu pour 40 min = **~1 min 50 par slide**. Ne lisez jamais les slides mot à mot : commentez les schémas, expliquez le *pourquoi* derrière les chiffres, et marquez un temps de pause de 2 secondes sur les transitions entre orateurs.

---

## Introduction (0:00 – 3:00)

### Slide 1 — Title Slide (`0:00 – 0:45`, 45 s) — **Aymane**
* Bonjour Professeur Zimányi, bonjour à tous.
* Aujourd'hui, nous présentons notre étude comparative sur les **Time Series Databases**, à travers deux systèmes représentatifs — **InfluxDB 2.7** et **TimescaleDB 2.x** — évalués face à une baseline relationnelle classique, **PostgreSQL 16**.
* Nous sommes répartis en deux sous-groupes : Wassim et moi-même couvrons les fondations théoriques et InfluxDB, tandis que Zakaria et Moncef se sont concentrés sur PostgreSQL, TimescaleDB et l'exécution du benchmark.

### Slide 2 — Application Context: Smart Water Metering (Vivaqua) (`0:45 – 2:15`, 1 min 30) — **Aymane**
* Pour ancrer notre évaluation dans un cas industriel concret, nous modélisons un opérateur public de distribution d'eau inspiré de **Vivaqua** à Bruxelles.
* Imaginez une flotte de compteurs d'eau intelligents envoyant une mesure de débit toutes les **10 secondes** via LoRaWAN ou NB-IoT. Le profil de charge est typique des TSDB : écritures massives en *append-only*, lectures analytiques sur des fenêtres récentes, et corrections ponctuelles rares mais critiques pour la facturation.
* Plutôt que d'inventer un générateur synthétique biaisé, nous adoptons le benchmark standard **TSBS** (`cpu-only`), qui a exactement la même structure à 10 secondes. À droite, vous voyez la correspondance 1:1 de nos 5 opérations : ingestion en flux (`COPY` / Line Protocol), supervision temps réel (`lastpoint`), détection de fuite ou pic de débit (`cpu-max-all-1` sur 1 heure), régulation hydraulique par commune (`double-groupby-all` par minute et région), et recalibration rétroactive d'un compteur (`update-single`).

### Slide 3 — Presentation Roadmap (`2:15 – 3:00`, 45 s) — **Aymane**
* Notre présentation est structurée en **3 parties équilibrées** :
  1. D'abord, les **fondations théoriques** en lien direct avec le cours INFO-H-415.
  2. Ensuite, l'**analyse interne des 3 architectures** (stockage, indexation, requêtage et cycle de vie).
  3. Enfin, le **protocole expérimental**, les résultats de $10^3$ à $10^6$ lignes, les preuves `EXPLAIN`, notre matrice CIO et l'ouverture vers MobilityDB.
* Je laisse la parole à Wassim pour la première partie.

---

## Part 1 : Theoretical Foundations & TSDBs (3:00 – 11:00)

### Slide 4 — Transition Part 1 (`3:00 – 3:15`, 15 s) — **Wassim**
* Commençons par situer les bases de données de séries temporelles par rapport aux bases temporelles classiques vues dans ce cours.

### Slide 5 — From Classical Temporal Databases to TSDBs (`3:15 – 5:45`, 2 min 30) — **Wassim**
* Dans le modèle relationnel classique en 1NF (Snodgrass 1999, ou les dimensions SCD Type 2 et les tables à périodes SQL:2011), on représente l'évolution dans le temps par **tuple timestamping** : chaque ligne porte un intervalle `[FromDate, ToDate)`.
* Cela pose trois goulots bien connus dans ce cours :
  1. **Duplication de stockage** dès qu'un seul attribut change.
  2. **Complexité du temporal coalescing** : fusionner des intervalles adjacents demande jusqu'à 3 sous-requêtes `NOT EXISTS` imbriquées en SQL standard.
  3. **Timeline splitting** : les agrégations temporelles imposent des jointures sur intervalles très coûteuses.
* À droite, les travaux récents d'**Ahmed, Gómez, Vaisman et Zimányi** (*The VLDB Journal*, 2025) montrent comment réconcilier *tuple* et **attribute timestamping** grâce aux types temporels compacts de MobilityDB (`tfloat`, `tint`).
* Dans l'ontologie temporelle du cours (instants vs périodes, temps valide vs temps de transaction), les **TSDB** couvrent un besoin complémentaire : les flux haute fréquence d'**instants de temps valide discrets** (*point timestamping*), où l'on ne modélise plus des états lents, mais des millions de mesures horodatées.

### Slide 6 — Time Series Databases: Requirements & Paradigms (`5:45 – 7:45`, 2 min) — **Wassim**
* D'après le survey de référence de **Jensen et al. (2017)**, un TSDB répond à quatre exigences architecturales :
  1. Absorber un fort débit d'écriture monotone.
  2. Compresser agressivement les timestamps (delta + Simple8b) et les valeurs continues (notamment le XOR de **Gorilla**, Pelkonen et al. 2015).
  3. Élaguer rapidement les partitions historiques hors fenêtre temporelle (*time-window pruning*).
  4. Calculer des agrégations par fenêtre glissante (*downsampling / roll-up*) à faible latence.
* Deux grands paradigmes s'opposent : les moteurs **NoSQL natifs** comme InfluxDB (dérivé d'un LSM-Tree, O'Neil et al. 1996, + index inversé sur tags) et les **extensions relationnelles hybrides** comme TimescaleDB (partitionnement chronologique automatisé dans PostgreSQL).
* Je passe la main à Aymane pour le modèle de données concret et les systèmes évalués.

### Slide 7 — Time-Series Data Model: Relational vs. Line Protocol (`7:45 – 9:30`, 1 min 45) — **Aymane**
* Voici concrètement à quoi ressemblent les données TSBS dans nos deux paradigmes :
* En haut, le **schéma relationnel** (PostgreSQL et TimescaleDB) : une table typée de 6 colonnes — `time`, 2 dimensions (`host`, `region`) et 3 métriques en `DOUBLE PRECISION`.
* En bas, le **Line Protocol** brut envoyé à InfluxDB : un format texte *schemaless* contenant les **10 tags** complets de TSBS (`hostname`, `region`, `datacenter`, `rack`, etc.), les **10 champs CPU** en entiers 64 bits (suffixe `i`), et le timestamp en nanosecondes.
* Point clé à retenir pour la suite : dans InfluxDB, une **série** est définie par le triplet `(measurement, ensemble complet des tags, field key)`. Avec 1 000 compteurs et 10 champs, InfluxDB gère donc **10 000 séries distinctes**. Et le suffixe `i` fait qu'InfluxDB utilise ici ses codecs entiers, pas le XOR flottant Gorilla.

### Slide 8 — Evaluated Systems Under Study (`9:30 – 11:00`, 1 min 30) — **Aymane**
* Voici nos trois moteurs déployés sous quotas Docker identiques (**2 vCPU, 4 Go RAM**) :
  * **PostgreSQL 16.16** (`postgres:16-alpine`) : notre baseline relationnelle, volontairement bien indexée pour éviter un homme de paille.
  * **InfluxDB 2.7.12** (`influxdb:2.7`) : l'archétype du TSDB NoSQL natif (TSM + TSI + Flux).
  * **TimescaleDB 2.32.0 sur PostgreSQL 16.15** : l'approche hybride avec Hypertables, chunks de 30 minutes, Chunk Pruning et SkipScan.
* Wassim va maintenant ouvrir la Partie 2 avec l'architecture interne d'InfluxDB.

---

## Part 2 : Architectural Analysis (11:00 – 22:00)

### Slide 9 — Transition Part 2 (`11:00 – 11:15`, 15 s) — **Wassim**
* Entrons dans le capot de nos trois moteurs : stockage, indexation, requêtage et gestion de cycle de vie.

### Slide 10 — InfluxDB 2.7: Storage Engine (TSM), Index (TSI) & Retention (`11:15 – 13:45`, 2 min 30) — **Wassim**
* InfluxDB 2.7 repose sur le moteur **TSM** (*Time-Structured Merge Tree*), une spécialisation du LSM-Tree en trois étapes :
  1. Chaque point est écrit séquentiellement dans un **WAL** disque + un cache RAM trié, transformant des écritures potentiellement désordonnées en I/O séquentielles.
  2. Une fois le seuil atteint, le cache est flushé en **fichiers TSM colonnaires immuables** groupés par série, avec des codecs dédiés (delta + Simple8b/RLE pour timestamps, delta + ZigZag + Simple8b pour nos entiers 64 bits, Gorilla XOR pour les flottants).
  3. Des compactions asynchrones fusionnent les niveaux en arrière-plan.
* Pour filtrer sur les tags sans saturer la RAM quand la cardinalité explose, InfluxDB utilise l'index inversé hybride **TSI** (mémoire + fichiers `mmap` disque). Et pour la rétention, les *Buckets* découpés en *Shard Groups* permettent de purger des partitions expirées par simple suppression de fichier, sans `VACUUM`.
* Petite précision de contexte : nous évaluons la génération **2.x** (TSM/TSI/Flux) ; depuis, InfluxData a pivoté vers **InfluxDB 3** (Apache Arrow, Parquet, SQL/InfluxQL) justement pour surmonter certaines limites de cardinalité et d'adoption de Flux.

### Slide 11 — InfluxDB 2.7: Upsert Semantics & Flux Query Pipeline (`13:45 – 15:45`, 2 min) — **Aymane**
* Deux spécificités d'InfluxDB 2.7 pèsent directement sur notre benchmark :
* À gauche : **il n'existe pas d'`UPDATE` SQL**. Modifier un point se fait par *upsert-by-overwrite* : il faut réécrire un point portant exactement la même mesure, **les 10 tags identiques**, le même champ et le même timestamp à la nanoseconde près. Si un seul tag manque, InfluxDB crée silencieusement une nouvelle série ! Notre script de benchmark lit donc les 10 tags de `host_0` avant de chronométrer l'écriture synchrone.
* À droite : voici la requête **Flux** exacte utilisée pour `double-groupby-all`. Flux enchaîne les opérateurs via le pipe `|>`. Le planificateur pousse bien les filtres simples au stockage, mais ici le `group(columns: ["region"])` regroupe 1 000 séries d'hôtes par région avant `aggregateWindow(every: 1m, fn: mean)`, ce qui — couplé à la sérialisation HTTP v2 — pèsera sur la latence en Partie 3.
* Je passe la parole à Moncef pour l'architecture de TimescaleDB.

### Slide 12 — TimescaleDB 2.x: Hypertables, Chunk Pruning & SkipScan (`15:45 – 18:00`, 2 min 15) — **Moncef**
* TimescaleDB adopte la philosophie inverse : c'est une **extension native de PostgreSQL 16**.
* Son abstraction centrale est l'**Hypertable** : vue par l'application comme une table SQL unique, elle est partitionnée automatiquement en sous-tables physiques appelées **Chunks**. Nous avons configuré l'intervalle à **30 minutes**, ce qui découpe notre jeu 1M en **6 chunks physiques**.
* Deux optimisations du planificateur font toute la différence :
  1. Le **Chunk Pruning** : le planificateur élimine avant exécution les chunks qui n'intersectent pas le prédicat temporel `WHERE`.
  2. Le **Custom Scan (`SkipScan`)** : sur l'index B-Tree local `(host, time DESC)` de chaque chunk, pour une requête `SELECT DISTINCT ON (host)`, TimescaleDB saute directement d'un `host` distinct au suivant sans lire les lignes intermédiaires.
* Enfin, TimescaleDB propose `drop_chunks()` (suppression de partition par `DROP TABLE`, sans `VACUUM`), la compression colonnaire hybride et les *Continuous Aggregates* — ces deux derniers ont été volontairement désactivés dans notre benchmark pour évaluer l'exécution brute sur lignes actives.

### Slide 13 — PostgreSQL 16: Relational Baseline Architecture (`18:00 – 19:45`, 1 min 45) — **Zakaria**
* Pour quantifier l'apport réel des TSDB, nous avons configuré une baseline **PostgreSQL 16** honnête et bien indexée : une table unique non partitionnée en pages de 8 Ko sous **MVCC**, mais équipée de deux index B-Tree ciblés — `(host, time DESC)` pour `lastpoint` et `update-single`, et `(time DESC)` pour les filtres de fenêtre temporelle.
* Ses limites structurelles sur des séries temporelles à grande échelle sont claires : pas de `SkipScan` natif (il faudrait écrire une CTE récursive `WITH RECURSIVE` non idiomatique), purges coûteuses par `DELETE` + `VACUUM` (bloat et WAL), et même si PostgreSQL 16 offre le partitionnement déclaratif, toute la gestion du cycle de vie, de la rétention et de la compression resterait à maintenir à la main.

### Slide 14 — Comparative Architectural Summary (`19:45 – 22:00`, 2 min 15) — **Zakaria**
* Ce tableau synthétise nos 6 axes de comparaison :
  * **Stockage :** fichiers colonnaires immuables TSM vs chunks PostgreSQL (ligne actif / colonnaire optionnel) vs heap monolithique.
  * **Indexation :** index inversé TSI vs B-Trees locaux + `SkipScan` vs B-Trees globaux.
  * **Langage :** Flux vs SQL complet + `time_bucket()` vs SQL standard + `date_trunc()`.
  * **Mises à jour & rétention :** overwrite par clé de série + suppression de shards vs MVCC + `drop_chunks()` vs MVCC + `DELETE`/`VACUUM`.
* Passons maintenant à la Partie 3 : comment ces architectures se comportent empiriquement de 1K à 1M de mesures. Moncef présente le protocole et les biais méthodologiques.

---

## Part 3 : Empirical Benchmark & Recommendations (22:00 – 36:00)

### Slide 15 — Transition Part 3 (`22:00 – 22:15`, 15 s) — **Moncef**
* Voici notre protocole expérimental, nos limites assumées et nos mesures.

### Slide 16 — Experimental Protocol & Two-Dimensional Scaling (`22:15 – 24:15`, 2 min) — **Moncef**
* À gauche, nos 4 facteurs d'échelle calibrés de $10^3$ à $10^6$ lignes. Remarquez le **scaling bidimensionnel** de TSBS : de 1K à 100K, c'est la cardinalité des compteurs qui augmente ($10 \rightarrow 1\,000$ sur 16 min 30, donc dans un seul chunk) ; de 100K à 1M, le nombre de compteurs reste fixe à 1 000 et c'est la **durée** qui est multipliée par 10 (2 h 46 min 30), créant les **6 chunks** nécessaires au pruning.
* À droite, l'isolation matérielle : chaque conteneur Docker est strictement plafonné à **2 vCPU et 4 Go RAM**. Surtout, nous avons banni `docker exec` du harnais de requêtes (qui ajoutait 70 à 90 ms de bruit IPC) pour connecter Python directement sur les sockets TCP (`psycopg2` et `influxdb-client`). Chaque opération tourne **6 fois** : le 1er run à froid est écarté, et on calcule la moyenne et l'écart-type sur les 5 runs warm via `time.perf_counter()`.

### Slide 17 — Evaluated Configurations & Threats to Validity (`24:15 – 26:30`, 2 min 15) — **Moncef**
* Avant de montrer les résultats, voici les **4 limites méthodologiques** que nous assumons en toute transparence :
  1. **Asymétrie de configuration :** l'image officielle TimescaleDB exécute `timescaledb-tune` au démarrage (`shared_buffers = 1 Go`, 1 worker), contre `128 Mo` et 2 workers par défaut sur `postgres:16-alpine`. Cela peut partiellement jouer sur `cpu-max-all-1` et `double-groupby` ; en revanche, le gain sur `lastpoint` ($37\times$ moins de buffers) est purement algorithmique.
  2. **Asymétrie de charge à l'ingestion :** InfluxDB ingère les 10 tags et 10 champs bruts de TSBS, contre 2 tags et 3 champs en SQL.
  3. **Statistiques & alignement :** `ANALYZE` n'a pas été forcé après bulk load (200 lignes estimées vs 1 000 réelles dans `SkipScan`), et la fenêtre d'1 heure s'aligne idéalement sur deux chunks de 30 minutes.
  4. **Périmètre :** la compression disque n'a pas été mesurée, les 5 runs warm répètent les mêmes prédicats (d'où de faibles $\sigma$), et Flux utilise `createEmpty: true` par défaut sur 1K–100K.

### Slide 18 — End-to-End Bulk-Load Ingestion Pipeline (`26:30 – 28:15`, 1 min 45) — **Moncef**
* Pour l'ingestion (`setup_and_stream.sh`), nous ne matérialisons aucun gros fichier sur disque : `tsbs_generate_data` streame en mémoire via des pipes POSIX vers `docker exec -i` (`gawk` + `psql COPY` pour SQL, `influx write` pour InfluxDB).
* À 1M de lignes, TimescaleDB et PostgreSQL chargent en **10,73 s** (~93k lignes/s) et **11,44 s** (~87k lignes/s) — un écart de 6 % dans la variance d'un run unique. InfluxDB met **22,72 s** (~44k lignes/s), ce qui reflète à la fois le parsing texte Line Protocol et le fait d'ingérer **$3,3\times$ plus de valeurs numériques** sur 10 tags.
* Je laisse Zakaria présenter les résultats détaillés des requêtes, les courbes et les plans `EXPLAIN`.

### Slide 19 — Query Latency Summary Table (`28:15 – 29:45`, 1 min 30) — **Zakaria**
* Voici le tableau complet de nos 4 requêtes de 1K à 1M de lignes (moyenne ± écart-type en millisecondes sur 5 runs warm).
* Un coup d'œil sur la colonne **1M** résume la hiérarchie :
  * Sur `update-single`, PostgreSQL (1,38 ms) et TimescaleDB (1,71 ms) restent sous les 2 ms contre 47,69 ms pour InfluxDB.
  * Sur les trois requêtes analytiques (`cpu-max-all-1`, `lastpoint`, `double-groupby`), **TimescaleDB est en tête partout** : 12,00 ms, 43,18 ms et 31,35 ms.
* Regardons les courbes log-log et les preuves `EXPLAIN` qui expliquent ces comportements.

### Slide 20 — Scaling Curves & EXPLAIN Proofs: `lastpoint` & `cpu-max-all-1` (`29:45 – 32:15`, 2 min 30) — **Zakaria**
* **À gauche (`lastpoint`) :** c'est notre résultat le plus robuste. Entre 100K et 1M — alors que le nombre d'hôtes est **fixe à 1 000** et seule la durée fait $\times 10$ — la courbe bleue de PostgreSQL décolle de 15,74 à **217,08 ms** ($\times 13,8$) et croise même InfluxDB ! Pourquoi ? `EXPLAIN (ANALYZE, BUFFERS)` montre un parcours complet des 1 000 000 d'entrées d'index : **1 007 973 accès buffers** (1 000 000 shared hits + 7 973 reads hors `shared_buffers`). En orange, TimescaleDB active `Custom Scan (SkipScan)` et tombe à **26 927 buffers** — **$37\times$ moins d'accès mémoire** — pour **43,18 ms** (gain **$5,0\times$**), croissant linéairement avec le nombre de chunks (6).
* **À droite (`cpu-max-all-1`) :** observez le *crossover* net entre 10K et 100K ! À petite échelle (1K–10K), PostgreSQL est légèrement devant (0,60 vs 0,70 ms) car TimescaleDB paie la planification hypertable sur un seul chunk. À 1M, le **Chunk Pruning** élimine **4 chunks sur 6 (67 %)** : 3 760 buffer hits contre 4 433 pour PostgreSQL, soit **12,00 ms vs 21,58 ms** ($1,8\times$). Par rigueur, notons une nuance : sur la capture `EXPLAIN` isolée, PostgreSQL (2 workers) était à 15,31 ms contre 17,61 ms pour TimescaleDB (1 worker) — preuve de l'effet du parallélisme et de la variance unitaire.

### Slide 21 — Scaling Curves: `double-groupby-all` & `update-single` (`32:15 – 34:15`, 2 min) — **Zakaria**
* **À gauche (`double-groupby-all`, 540 lignes à 1M) :** TimescaleDB boucle en **31,35 ms**, $2,5\times$ plus vite que PostgreSQL (78,93 ms — effet combiné du pruning, de `Parallel Append` et du `shared_buffers` à 1 Go) et $4,0\times$ plus vite qu'InfluxDB (**124,73 ms**). Pour InfluxDB, on observe clairement un plancher horizontal de ~40–48 ms dû au client HTTP v2, auquel s'ajoute entre 10K et 1M le coût du regroupement en mémoire des 1 000 séries par `region` avant `aggregateWindow(fn: mean)` (que nous n'avons pas vérifié au profiler Flux).
* **À droite (`update-single`) :** deux bandes parfaitement plates ! PostgreSQL (1,38 ms) et TimescaleDB (1,71 ms) sont dominés par l'aller-retour TCP et le `COMMIT` MVCC sur chunks non compressés, sans aucune dégradation jusqu'à 1M. InfluxDB reste collé à son plancher HTTP synchrone de 47,69 ms.

### Slide 22 — Decision Matrix for CIOs & Vivaqua Capacity Planning (`34:15 – 36:00`, 1 min 45) — **Zakaria**
* En traduisant ces mesures pour un DSI :
  * **TimescaleDB** est l'architecture de référence dès qu'il faut croiser télémétrie haute fréquence et données métier SQL/PostGIS (cas Vivaqua).
  * **InfluxDB** reste très pertinent pour l'observabilité IT pure, *schemaless*, sans jointures relationnelles complexes.
  * **PostgreSQL vanille** convient aux volumes modérés, mais exige un partitionnement manuel pour passer à l'échelle.
* En bas, notre mise en garde sur le **dimensionnement Vivaqua** : 100 000 compteurs toutes les 10 s représentent **10 000 lignes/s** (~864 M lignes/jour). Nos bulk loads atteignent 93k/87k/44k lignes/s, mais soyons lucides : **1M lignes ne représente que 100 secondes** de ce flux réel. Valider la tenue sur plusieurs jours, la compression disque et la cardinalité TSI au-delà de 100K séries reste un travail futur.
* Je redonne la parole à Wassim et Aymane pour la perspective théorique et la conclusion.

---

## Perspectives & Conclusion (36:00 – 40:00)

### Slide 23 — Theoretical Perspective: TSDBs vs. MobilityDB (`36:00 – 38:00`, 2 min) — **Wassim**
* Pour boucler avec le cours INFO-H-415 et l'article d'**Ahmed, Gómez, Vaisman et Zimányi (VLDBJ 2025)** :
* Les TSDB comme InfluxDB et TimescaleDB optimisent le **point timestamping discret** en co-localisant les séries sur disque (blocs TSM ou chunks segmentés par `host`) et en intégrant des opérateurs natifs comme `time_bucket()`.
* **MobilityDB**, lui, réconcilie *tuple* et **attribute timestamping** pour des **évolutions continues** avec interpolation (`tfloat`, `tgeompoint`), éliminant les requêtes SQL de coalescing et de timeline splitting.
* Pour un opérateur urbain comme Vivaqua, la perspective la plus naturelle est donc une **architecture unifiée dans PostgreSQL** : **TimescaleDB** pour les compteurs d'eau fixes, **MobilityDB** pour le suivi des flottes mobiles de maintenance, et **PostGIS** pour la topologie du réseau.

### Slide 24 — Conclusion & Questions (`38:00 – 40:00`, 2 min) — **Aymane**
* En résumé, quatre points clés à retenir :
  1. Un SGBDR non partitionné sature vite sur les requêtes *last-value* : PostgreSQL grimpe à 217 ms et dépasse le million d'accès buffers à 1M de lignes.
  2. **TimescaleDB** s'impose sur les charges hybrides télémétrie + SQL grâce à `SkipScan` ($5\times$, $37\times$ moins de buffers), au Chunk Pruning ($1,8\times$, 67 % d'exclusion), et aux roll-ups ($4\times$ vs Flux), tout en gardant ACID et PostGIS.
  3. **InfluxDB 2.7** brille pour l'observabilité *schemaless* avec un modèle d'écriture TSM/TSI propre et des purges instantanées, mais reste pénalisé sur les agrégations analytiques multi-séries par son plancher HTTP et le regroupement Flux.
  4. Enfin, toutes nos limites (asymétries `shared_buffers` et payload d'ingestion, échelle 1M = 100 s) sont documentées de façon transparente.
* Merci beaucoup pour votre attention ! Nous sommes prêts pour vos questions.

---

## Fiche Anti-Pièges — Questions Probables de Prof. Zimányi (Q&A)

1. **« Pourquoi ne pas avoir aligné `shared_buffers` à 1 Go sur PostgreSQL aussi ? »**
   * *Réponse :* Nous avons testé les images Docker officielles *out-of-the-box* sous quotas identiques (2 vCPU, 4 Go RAM), et TimescaleDB exécute `timescaledb-tune` automatiquement. Nous le documentons explicitement dans *Threats to validity* : cela peut expliquer une partie du gain sur `cpu-max-all-1` et `double-groupby`, mais **pas** le gain $5\times$ / $37\times$ moins de buffers sur `lastpoint`, qui est purement algorithmique (`SkipScan`).
2. **« PostgreSQL aurait pu faire un loose index scan avec `WITH RECURSIVE` ou du partitionnement déclaratif, non ? »**
   * *Réponse :* Tout à fait — nous le mentionnons dans le rapport (Sections 2.2.2 et 2.4). L'intérêt de TimescaleDB n'est pas de rendre possible l'impossible, mais d'automatiser la création de chunks, la rétention (`drop_chunks`), la compression colonnaire et d'injecter `SkipScan` de manière transparente sur du SQL idiomatique (`DISTINCT ON`).
3. **« Pourquoi InfluxDB est-il bloqué à ~47 ms même à 1K lignes ? »**
   * *Réponse :* Ce plancher reflète l'overhead du protocole HTTP v2 + compilation/planification Flux + désérialisation Python (`FluxTable`), et pour `update-single` l'acquittement synchrone d'écriture. Nous ne l'avons pas isolé avec une requête triviale, ce qui explique pourquoi nous n'attribuons pas le facteur $4\times$ au seul moteur TSM.
4. **« Votre ingestion compare 10 tags/10 champs côté InfluxDB contre 2 tags/3 champs côté SQL ! »**
   * *Réponse :* Exact, nous l'avons explicitement mis en évidence (Table 1, Section 2.4, Slide 18). C'est un biais qui pénalise la vitesse brute d'InfluxDB (22,72 s), et la durée mesurée inclut aussi le pipeline `tsbs_generate_data | gawk | docker exec`.
5. **« 1M de lignes, est-ce que ça prouve vraiment que ça tient pour 100 000 compteurs Vivaqua ? »**
   * *Réponse :* Non, 1M lignes ne correspond qu'à **100 secondes** du flux réel (864 M lignes/jour). Cela démontre le débit de pointe en bulk load sur 2 vCPU, mais pas encore la tenue multi-jours (compression disque, compaction TSM, taille d'index dépassant la RAM).
6. **« Et InfluxDB 3 ? Flux est déprécié non ? »**
   * *Réponse :* Oui, nous avons évalué InfluxDB 2.7 (architecture TSM/TSI/Flux encore très répandue et open source complet), et nous notons explicitement le pivot d'InfluxDB 3 vers Apache Arrow/Parquet et SQL/InfluxQL pour résoudre les limites de cardinalité et d'ergonomie de Flux.
