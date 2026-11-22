# Benchmark Workload Operations

Ce document détaille les requêtes exactes exécutées par le banc d'essai (`benchmark_direct.py` et `run_all_scales.py`) pour chaque moteur de base de données.

---

## 1. `update-single` (Recalibration ponctuelle de compteur)

Mutation unitaire ciblée sur un compteur (`host_0`) à un instant précis (`2026-01-01 00:00:00+00`).

* **PostgreSQL 16 & TimescaleDB 2.x (SQL)** :
  ```sql
  UPDATE cpu SET usage_user = 99 WHERE host = 'host_0' AND time = '2026-01-01 00:00:00+00';
  ```
* **InfluxDB 2.7 (Line Protocol via Write API synchrone)** :
  *Écrasement in-place (upsert-by-overwrite) avec correspondance exacte des 10 tags de l'entité et du timestamp nanoseconde :*
  ```text
  cpu,arch=x64,datacenter=eu-central-1b,hostname=host_0,os=Ubuntu16.04LTS,rack=6,region=eu-central-1,service=19,service_environment=test,service_version=1,team=SF usage_user=99i 1767225600000000000
  ```

---

## 2. `cpu-max-all-1` (Alerte pic de débit / rupture de canalisation)

Calcul du pic maximal scalaire sur une fenêtre glissante d'une heure (`2026-01-01 00:00:00+00` à `2026-01-01 01:00:00+00`).

* **PostgreSQL 16 & TimescaleDB 2.x (SQL)** :
  ```sql
  SELECT MAX(usage_user) 
  FROM cpu 
  WHERE time >= '2026-01-01 00:00:00+00' AND time < '2026-01-01 01:00:00+00';
  ```
* **InfluxDB 2.7 (Flux)** :
  ```flux
  from(bucket: "devops")
    |> range(start: 2026-01-01T00:00:00Z, stop: 2026-01-01T01:00:00Z)
    |> filter(fn: (r) => r._measurement == "cpu" and r._field == "usage_user")
    |> max()
    |> group()
    |> max()
  ```

---

## 3. `lastpoint` (Supervision en temps réel de l'état du réseau)

Récupération de la dernière valeur de télémétrie enregistrée pour l'ensemble des compteurs actifs.

* **PostgreSQL 16 & TimescaleDB 2.x (SQL)** :
  ```sql
  SELECT DISTINCT ON (host) time, host, usage_user 
  FROM cpu 
  ORDER BY host, time DESC;
  ```
* **InfluxDB 2.7 (Flux)** :
  ```flux
  from(bucket: "devops")
    |> range(start: 2025-01-01T00:00:00Z, stop: 2027-01-01T00:00:00Z)
    |> filter(fn: (r) => r._measurement == "cpu" and r._field == "usage_user")
    |> last()
  ```

---

## 4. `double-groupby-all` (Agrégation spatio-temporelle / régulation hydraulique)

Agrégation du débit moyen par fenêtre de 1 minute et par zone géographique (`region`) sur 1 heure (retourne 540 lignes à l'échelle 1M).

* **PostgreSQL 16 (SQL standard)** :
  ```sql
  SELECT date_trunc('minute', time) AS minute, region, AVG(usage_user) 
  FROM cpu 
  WHERE time >= '2026-01-01 00:00:00+00' AND time < '2026-01-01 01:00:00+00' 
  GROUP BY minute, region;
  ```
* **TimescaleDB 2.x (SQL étendu via `time_bucket`)** :
  ```sql
  SELECT time_bucket('1 minute', time) AS minute, region, AVG(usage_user) 
  FROM cpu 
  WHERE time >= '2026-01-01 00:00:00+00' AND time < '2026-01-01 01:00:00+00' 
  GROUP BY minute, region;
  ```
* **InfluxDB 2.7 (Flux)** :
  ```flux
  from(bucket: "devops")
    |> range(start: 2026-01-01T00:00:00Z, stop: 2026-01-01T01:00:00Z)
    |> filter(fn: (r) => r._measurement == "cpu" and r._field == "usage_user")
    |> group(columns: ["region"])
    |> aggregateWindow(every: 1m, fn: mean)
  ```
