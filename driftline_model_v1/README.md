# Driftline data model v1

    python3 run.py              # raw CSVs in data/ -> driftline.duckdb + output/mart_*.csv
    python3 -m pytest -q tests  # 15 tests, rebuilds from scratch

- `sql/01_staging.sql`, `02_core.sql`, `03_marts.sql`: the model
- `docs/design.md`: design doc · `note_to_maya.md`: client note · `questions.md`: open questions + assumptions · `ai_trail.md`: AI trail
- New month: put each month's export in `data/YYYY-MM-DD/` (the pull date, with its `shopify/` and `rechargeapps/` folders inside; or `--data DIR`) and re-run. Keep earlier pulls: the latest pull wins for any row exported twice.

Do not share `data/`, `driftline.duckdb` or `output/`: they contain customer emails.
