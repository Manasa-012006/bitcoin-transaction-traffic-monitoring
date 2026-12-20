# TRINETRA

### Thinking and Finding Clues Beyond the Normal Eyes

**Smart India Hackathon 2026 · Problem Statement SIH26146 ·
AI-Powered Monitoring & Analysis of Bitcoin Transaction Traffic**

> **Data disclaimer.** Everything Trinetra is shown working on is **synthetic**,
> produced by its own generator (`datagen/`). No real Bitcoin user data is used.
> The IP addresses in the generated data are **randomly generated** public-range
> addresses; a GeoIP/ASN lookup on one says nothing about any real person or
> company. All detection figures below measure how well the system recovers
> patterns that were deliberately injected, **not real-world accuracy**.

---

## 1. Project Overview

Trinetra is an **offline** investigation tool. It ingests bulk Bitcoin
transaction and network-relay metadata. It then links network-layer
observations (IP, port, timing, country, ASN) to blockchain-layer data
(addresses, TXIDs, amounts). Machine learning turns that into a **ranked queue
of explainable investigative leads**. An investigator works the queue in a web
dashboard.

It needs no internet connection, no cloud service, no database server and no
API keys. The whole system is one Python process with an embedded DuckDB file.

## 2. SIH Problem Statement

**SIH26146 — AI-Powered Monitoring & Analysis of Bitcoin Transaction Traffic.**
Build a system that analyses Bitcoin transaction traffic together with its
network metadata. It must correlate IP-level observations with wallet activity,
cluster entities, and use AI/ML to surface suspicious activity for
investigators.

## 3. Problem

- Bitcoin is pseudonymous. Addresses are cheap and a single actor can use
  thousands of them.
- Illicit flows hide inside large volumes of ordinary traffic. Examples are
  ransomware collection, mixing, layering and peeling chains.
- The blockchain alone shows *what* moved. It does not show *where it entered
  the network*. The network-relay layer holds that, but is rarely joined to it.
- Investigators need **leads they can check**, not a black-box score. Evidence
  must also be handled in a way that stands up to review.
- Sensitive investigations often run on **air-gapped machines**, so cloud tools
  are not an option.

## 4. Proposed Solution

Trinetra runs a pipeline of twelve restartable stages. The pipeline:

1. Resolves addresses into **entities**.
2. Attributes each transaction to the IP that first relayed it, with a
   confidence score.
3. Builds a **graph** that joins entities, transactions, IPs and ASNs.
4. Computes **73 features** per entity.
5. Scores every entity with an **ML ensemble**.

The output is a calibrated, ranked alert queue. Each alert names the pattern it
most resembles and **explains why** (SHAP). An analyst can open the case, look
at the linked graph, record a decision and export a court-style evidence
bundle.

## 5. Key Features

Everything listed here is implemented and tested in this repository.

- **Schema-agnostic ingest.**
  - Reads CSV, JSON and XML through YAML field mappings (`config/mappings/`).
  - `trinetra inspect` drafts a mapping for a file it has never seen.
  - Bad rows are **quarantined with a reason**, not silently dropped.
- **Offline GeoIP/ASN enrichment.** Uses DB-IP Lite `.mmdb` databases. The
  database vintage is recorded on every row.
- **Entity resolution.** Common-input-ownership clustering (union-find) with a
  conservative change heuristic.
- **IP ↔ wallet correlation.** First-relay attribution with an
  inverse-frequency confidence.
- **Transaction/entity graph.** Includes community detection and graph
  embeddings (random walks → PPMI → truncated SVD).
- **Detection ensemble.**
  - Multi-class XGBoost over benign plus 7 typologies.
  - Isolation forest (unsupervised).
  - Temporal activity profile (linear autoencoder, solved exactly by SVD).
  - Isotonic calibration, so scores are probabilities.
- **Explainability.** Per-alert TreeSHAP reasons, the evidence subgraph and a
  counterfactual (`trinetra explain`).
- **Behavioural discovery.** HDBSCAN clusters entities by behaviour, including
  those that fit no known pattern.
- **Investigator dashboard** (React). Nine views: Overview, Alert queue, Link
  analysis, Geography, Triage, Watchlist, Model metrics, Data quality, Audit
  trail. There is also a per-entity profile page.
- **Case management.**
  - Case states, assignment, append-only notes and watchlists.
  - Saved queries and an audit trail.
  - Analyst feedback flows into `trinetra retrain`.
- **Evidence export.** `trinetra export` writes HTML, JSON and PDF. Each output
  carries a SHA-256 of every source file, the model version, the GeoIP vintage
  and the stated limitations.
- **Fully offline.** No network access at runtime. The dashboard is pre-built
  and served locally.

## 6. System Architecture

```
 CSV / JSON / XML  ──►  Ingest (YAML field map, validation, quarantine)
                              │
                              ▼
                     DuckDB store (embedded, one file)
                              │
      ┌───────────────┬───────┴────────┬──────────────────┐
      ▼               ▼                ▼                  ▼
 GeoIP/ASN      Entity resolution   IP ↔ entity       Graph + communities
 enrichment     (common input)      first-relay        + embeddings
      └───────────────┴───────┬────────┴──────────────────┘
                              ▼
                   Feature store (73 features)
                              ▼
     ML ensemble: XGBoost typology · isolation forest · temporal profile
                              ▼
          Calibration (isotonic) → ranked alerts → TreeSHAP reasons
                              ▼
     FastAPI (loopback only) ──► React dashboard · case workflow · export
```

## 7. Technical Approach

- **Two kinds of fact.** A TXID is a *blockchain fact*, stored once per
  transaction. A row is a *network observation*: which peer relayed it, when
  and to whom. The same transaction is legitimately seen from many peers.
  Keeping these separate is what makes IP ↔ wallet correlation possible.
- **Exact arithmetic.** Amounts are `Decimal` / `DECIMAL(18,8)`, never
  `float`. Float error at the 1e-8 level would be learned as a fake signal.
- **Parsers never hard-code column names.** Everything resolves through a YAML
  field map, so a new data source is a config file, not a code change.
- **Leakage control.** Train/test splits are by entity. Every reported metric
  is out-of-fold.
- **Restartable pipeline.** Each stage has its own CLI verb and writes its
  output to disk.

## 8. Data Flow

`generate` → `ingest` → `enrich` (GeoIP) → `cluster` (entities) → `graph` →
`embed` → `sequence` (temporal) → `featurize` → `score` (isolation forest) →
`train` (XGBoost) → `fuse` (calibrated ranking) → `discover` (HDBSCAN)

`trinetra pipeline` runs all twelve stages. Each is also a separate command.
`trinetra --help` lists them all.

## 9. AI/ML Approach

| Component | Technique | Purpose |
|---|---|---|
| Typology classifier | Multi-class XGBoost (benign + 7 typologies) | Main ranking signal; names the pattern an alert resembles |
| Anomaly baseline | Isolation forest | Label-free signal for unnamed patterns |
| Graph representation | Biased random walks → PPMI → truncated SVD (16 dims) | Structural position of each entity |
| Temporal profile | Linear autoencoder solved exactly by SVD | Activity-rhythm features |
| Calibration | Cross-fitted isotonic regression | Turns the score into a probability |
| Discovery | HDBSCAN | Behavioural groups, including "belongs nowhere" |
| Explanation | TreeSHAP | Per-alert reasons |

The seven synthetic typologies are:
- peeling chain
- layering fan-out
- layering fan-in
- mixer round
- ransomware collection
- rapid cross-border
- darknet cash-out

**Measured results** (500k observations, seed 42; 8,850 scored entities; 319
labelled illicit, a 3.6% base rate):

| Metric | Value |
|---|---|
| Precision@100 | **98%** |
| Precision@200 | 64% |
| Recall@200 | 40% |
| Cross-validated PR-AUC | **0.475 ± 0.058**, against a 0.036 random baseline |
| Hand-written rules baseline PR-AUC | 0.048. The model reaches about 10× this |
| Brier score after calibration | 0.023 |

The source is `docs/ppt-assets/eval-final.json`. It is reproducible with
`trinetra eval`.

Weak spots are reported, not hidden. Ransomware collection and rapid
cross-border are the weakest classes, with about 15% recall each in the top 200.

## 10. Transaction Graph Analysis

- The graph is heterogeneous. Its nodes are entities, transactions, IPs and
  ASNs.
- It has communities (`trinetra graph`) and per-entity embeddings.
- The **Link analysis** view draws an alert's neighbourhood:
  - payers flowing **in**
  - counterparties flowing **out**
  - the IPs that relayed its transactions
- A ransomware collection point shows up as many inbound payers converging on
  one entity.

## 11. Suspicious Activity Detection

- Every entity gets a fused risk score. The top 200 become alerts, ranked by
  calibrated probability.
- Each alert records the typology it **most resembles**, with a probability.
- An alert is a **lead, not a verdict**. The dashboard and every export say so.
- Watchlists flag identifiers the analyst cares about regardless of score.

## 12. Explainable Alert Generation

Every alert carries:
- its **top SHAP reasons**, each with direction (raises or lowers the score);
- the transactions, addresses and relaying IPs behind it;
- IP attribution **confidence**, country and ASN, including a flag for
  anonymiser or hosting ASNs.

`trinetra explain <entity>` adds the evidence subgraph and a counterfactual.
`trinetra export <entity>` produces the filing copy (PDF), a readable copy
(HTML) and a machine copy (JSON). Each includes SHA-256 provenance and the
limitations of the evidence.

## 13. Technology Stack

| Layer | Technology |
|---|---|
| Language | Python 3.11 / 3.12 |
| Storage | DuckDB 1.1 (embedded), PyArrow, pandas |
| ML | XGBoost 2.1, scikit-learn 1.6, SHAP 0.46, SciPy, NetworkX |
| GeoIP | geoip2 / maxminddb with DB-IP Lite (CC BY 4.0) |
| API | FastAPI + Uvicorn, bound to 127.0.0.1 |
| Dashboard | React + TypeScript + Vite; Cytoscape.js for graphs |
| Evidence | ReportLab (PDF, pure Python) |
| CLI | Typer |
| Tests | pytest (219 tests), ruff |

## 14. Project Structure

```
Trinetra/
├── src/trinetra/        the pipeline, one package per layer
│   ├── ingest/          parsers, field mapping, validation, quarantine
│   ├── enrich/          offline GeoIP / ASN
│   ├── store/           DuckDB schema and access
│   ├── entity/          address clustering (common input), IP ↔ entity links
│   ├── graph/           entity/transaction graph and communities
│   ├── features/        the 73-feature store
│   ├── models/          XGBoost, isolation forest, graph embeddings,
│   │                    temporal profile, calibration, HDBSCAN, rules
│   │                    baseline, evaluation, analyst feedback
│   ├── alerts/          cases, watchlists, evidence export (HTML/JSON/PDF)
│   ├── api/             FastAPI app (serves the dashboard too)
│   ├── pipeline.py      the twelve stages end to end
│   └── cli.py           the `trinetra` command (incl. explain, counterfactual)
├── datagen/             synthetic generator with labelled typologies
├── frontend/            React dashboard; dist/ is committed (pre-built)
├── models/              shipped trained model + manifest (JSON)
├── config/mappings/     YAML field mappings
├── data/
│   ├── samples/         small committed fixtures (CSV / JSON / XML)
│   └── geoip/           GeoIP databases + MANIFEST.txt (pinned checksums)
├── scripts/             demo, deck, benchmark, release, wheelhouse tooling
├── docs/                architecture, write-up, model card, SIH kit, assets
├── tests/               pytest suite
├── requirements.txt     pinned runtime dependencies
├── requirements-dev.txt + test / lint tools
├── pyproject.toml
├── Makefile             setup / test / pipeline / serve shortcuts
└── .env.example         optional settings (no secrets are needed)
```

## 15. Installation

**Requirements:** Python **3.11 or 3.12**. Python 3.13 is not supported by the
pinned SHAP version. You need about 3 GB of free disk for the generated data.
Node.js is **not** needed to run the project, because the dashboard is
pre-built.

**macOS / Linux**

```bash
brew install libomp            # macOS only: XGBoost needs the OpenMP runtime
python3.12 -m venv venv
source venv/bin/activate
pip install --upgrade pip
pip install -r requirements-dev.txt
pip install -e .
trinetra info                  # shows which prerequisites are present
```

**Windows (PowerShell)**

```powershell
py -3.11 -m venv venv
.\venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
pip install -r requirements-dev.txt
pip install -e .
trinetra info
```

**GeoIP databases.** The pinned DB-IP Lite files (2026-09 vintage) go in
`data/geoip/`:
- `dbip-city-lite.mmdb`
- `dbip-asn-lite.mmdb`

The checksums are in `data/geoip/MANIFEST.txt`. The files are **not in git**,
because the city database is over GitHub's 100 MB file limit. Get them from
this project's GitHub Release, or from the submission ZIP. Without them the
pipeline still runs, but it skips GeoIP enrichment. Relay rows then show no
country or ASN, and exact ranks and probabilities differ slightly from the
figures here.

For an air-gapped Linux machine there is also an offline path:
`scripts/build_wheelhouse.sh` (run once, online), then `install.sh`.

## 16. Environment Variables

**None are required, and no secrets are used.** See `.env.example`:

| Variable | Default | Purpose |
|---|---|---|
| `TRINETRA_DATA_DIR` | `data/` | Where a run writes its database, generated data and models |
| `BENCH_SCRATCH` | `data/_bench` | Scratch directory for `scripts/benchmark.py` only |

## 17. How to Run

```bash
# 1. build the data and models (about 5 minutes, deterministic with --seed)
trinetra pipeline --rows 500000 --seed 42 --reset

# 2. start the dashboard
trinetra serve
```

Open **http://127.0.0.1:8000/app/**.

`python -m trinetra.cli …` works the same as `trinetra …`. The `make` targets
(`make setup`, `make test`, `make pipeline`, `make serve`) wrap the same
commands.

Run the tests with:

```bash
pytest
```

## 18. Demo Workflow

The demo runs on a **disposable copy** of the data, so rehearsals never touch
the real data:

```bash
python scripts/demo/demo.py reset   # fresh copy in data/demo (stop the server first)
python scripts/demo/demo.py check   # must end in READY
python scripts/demo/demo.py serve   # http://127.0.0.1:8020/app/
```

The walkthrough follows these steps:
1. **Overview** of the ingested traffic.
2. **Alert queue**: search for `C000219`.
3. **Entity profile**: it most resembles *ransomware collection*, p ≈ 0.96. The
   top SHAP reason is the spread of received amounts. Its transaction has
   **33 inputs → 1 output, 8.24 BTC**, and the relaying IP is on a
   hosting/anonymiser ASN with low confidence.
4. **Link analysis**: 33 payers converging on one collector.
5. **Triage**: escalate the case and add a note.
6. `trinetra export C000219`: evidence bundle in PDF, HTML and JSON.

The full 2-minute script with narration is in `docs/sih/DEMO_KIT.md` and
`docs/sih/Trinetra_Demo_Video_Script.docx`.

## 19. Screenshots

| Alert queue | Link analysis | Model metrics |
|---|---|---|
| ![Alert queue](docs/ppt-assets/screens/alerts-hero.png) | ![Link analysis](docs/ppt-assets/screens/graph-panel.png) | ![Model metrics](docs/ppt-assets/screens/metrics-panel.png) |

## 20. Expected Output

- **`trinetra pipeline`** prints a stage table ending in
  `pipeline complete`. For example:

  ```
  generate   499,860 observations, 166,666 transactions
  featurize  8,850 entities x 73 features
  train      319 positives, CV PR-AUC ≈ 0.47
  fuse       200 alerts, Brier 0.034 -> 0.023
  ```

- **`demo.py check`** ends in `READY`.
- **The dashboard** shows 200 ranked alerts. Each has a typology, probability,
  SHAP reasons, its transactions and its relay IPs.
- **`trinetra export`** writes `<entity>_evidence.pdf`, `.html` and `.json`.

## 21. Future Scope

These are **not implemented yet**:
- real-time / streaming ingest from a live Bitcoin node
- validation on real, labelled investigative data
- multi-user access with authentication and roles
- per-typology feature sets, to lift the weakest classes
- scale testing beyond 500k observations on a single machine

## 22. Team Information

| | |
|---|---|
| Team Name | Sentinels |
| Team ID | 172739 |
| Problem Statement ID | 26146 |
| Problem Statement | AI-Powered Monitoring & Analysis of Bitcoin Transaction Traffic |
| Theme | Blockchain & Cybersecurity |
| PS Category | Software |

---

### Limitations

- **Address clustering is heuristic.** CoinJoin and other collaborative
  spending merge unrelated parties.
- **IP attribution is probabilistic.** NAT, VPN and Tor break the link between
  a relaying peer and an originator. A link is evidence, never identification.
- **Labels are synthetic.** The metrics measure pattern recovery on our own
  generator.
- **GeoIP is a dated snapshot.** Each row records the database vintage it was
  looked up in.

More detail is in `docs/writeup.md`, `docs/model_card.md` and
`docs/architecture.md`.

GeoIP data by DB-IP (https://db-ip.com), licensed under CC BY 4.0.
