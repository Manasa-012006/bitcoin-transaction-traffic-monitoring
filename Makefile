# Trinetra -- SIH26146
#
# Target platform is Linux (Ubuntu 24.04 LTS, which ships Python 3.12).
# Development also works on Windows; every path in the codebase goes through
# pathlib so the two stay interchangeable.

PYTHON  ?= python3
VENV    ?= .venv
BIN     := $(VENV)/bin
PY      := $(BIN)/python
PIP     := $(PY) -m pip

# On Windows the venv puts executables in Scripts/ rather than bin/.
ifeq ($(OS),Windows_NT)
	BIN := $(VENV)/Scripts
	PY  := $(BIN)/python.exe
endif

.DEFAULT_GOAL := help
.PHONY: help setup setup-offline wheelhouse samples test lint fmt info \
        gen ingest pipeline serve demo verify release offline-check clean distclean

help:  ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
	  | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'

# --------------------------------------------------------------------------- #
# environment                                                                  #
# --------------------------------------------------------------------------- #

setup:  ## Create the venv and install dependencies (needs a network)
	$(PYTHON) -m venv $(VENV)
	$(PIP) install --upgrade pip
	$(PIP) install -r requirements-dev.txt
	$(PIP) install -e .
	@echo "ready -- run 'make info'"

setup-offline:  ## Install from the bundled wheelhouse, with no network at all
	$(PYTHON) -m venv $(VENV)
	$(PIP) install --no-index --find-links=wheelhouse/ --upgrade pip
	$(PIP) install --no-index --find-links=wheelhouse/ -r requirements.txt
	$(PIP) install --no-index --find-links=wheelhouse/ --no-build-isolation -e .
	@echo "ready (offline) -- run 'make info'"

wheelhouse:  ## Download every wheel for offline install (run this while online)
	./scripts/build_wheelhouse.sh

# --------------------------------------------------------------------------- #
# development                                                                  #
# --------------------------------------------------------------------------- #

samples:  ## Regenerate the committed test fixtures in data/samples/
	$(PY) scripts/make_samples.py

test:  ## Run the test suite
	$(PY) -m pytest

lint:  ## Check formatting and lint rules
	$(PY) -m ruff check src tests scripts datagen

fmt:  ## Auto-fix what can be auto-fixed
	$(PY) -m ruff check --fix src tests scripts datagen

info:  ## Show resolved paths and which prerequisites are present
	$(PY) -m trinetra.cli info

# --------------------------------------------------------------------------- #
# pipeline                                                                     #
# --------------------------------------------------------------------------- #

ROWS ?= 100000
SEED ?= 42

gen:  ## Generate the synthetic dataset (ROWS=... SEED=...)
	$(PY) -m trinetra.cli gen --rows $(ROWS) --seed $(SEED)

ingest:  ## Ingest the generated dataset
	$(PY) -m trinetra.cli ingest data/generated/observations.csv

pipeline:  ## Run every stage end to end
	$(PY) -m trinetra.cli pipeline --rows $(ROWS) --seed $(SEED)

serve:  ## Serve the API and dashboard on http://127.0.0.1:8000
	$(PY) -m trinetra.cli serve

demo: pipeline serve  ## One command: build everything, then serve it

# --------------------------------------------------------------------------- #
# verification                                                                 #
# --------------------------------------------------------------------------- #

verify: lint test  ## Lint plus the full test suite

release:  ## Build the offline release tarball (needs a populated wheelhouse)
	./scripts/make_release.sh

offline-check:  ## Prove the pipeline runs with no network (Linux only)
	@echo "network interfaces inside the namespace:"
	@unshare -rn ip -o link show | sed 's/^/  /'
	@echo "running the full pipeline with no route out..."
	unshare -rn $(PY) -m trinetra.cli pipeline --rows $(ROWS) --seed $(SEED)
	@echo ""
	@echo "PASS -- every stage completed with loopback only"

# --------------------------------------------------------------------------- #
# housekeeping                                                                 #
# --------------------------------------------------------------------------- #

clean:  ## Remove generated data and caches, keep the venv
	rm -rf data/generated/* data/trinetra.duckdb data/trinetra.duckdb.wal data/quarantine
	find . -type d -name __pycache__ -prune -exec rm -rf {} +
	rm -rf .pytest_cache .ruff_cache

distclean: clean  ## Also remove the venv
	rm -rf $(VENV)
