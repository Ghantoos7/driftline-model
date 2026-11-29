"""Build the Driftline model from raw exports: python3 run.py [--data DIR] [--db FILE]

Runs sql/01_staging.sql -> 02_core.sql -> 03_marts.sql in DuckDB and writes every mart to output/.
"""
import argparse, pathlib, duckdb

ROOT = pathlib.Path(__file__).parent

def build(data_dir, db_path, out_dir):
    db_path.unlink(missing_ok=True)          # always rebuild from raw files
    con = duckdb.connect(str(db_path))
    data_dir = pathlib.Path(data_dir).resolve().as_posix()
    params = {"data": data_dir}
    for name in ["01_staging.sql", "02_core.sql"]:
        con.execute((ROOT / "sql" / name).read_text().replace("{data}", data_dir))
    # last complete month = the month before the latest order in the pull
    latest = con.execute("select max(created_month) from stg_shopify_order_lines").fetchall()[0][0]
    as_of = con.execute(f"select strftime(('{latest}-01')::date - interval 1 month, '%Y-%m')").fetchall()[0][0]
    con.execute((ROOT / "sql" / "03_marts.sql").read_text().replace("{as_of_month}", as_of))
    out_dir.mkdir(exist_ok=True)
    marts = [r[0] for r in con.execute(
        "select table_name from information_schema.tables where table_name like 'mart_%' order by 1").fetchall()]
    for m in marts:
        con.execute(f"copy (select * from {m} order by all) to '{(out_dir / (m + '.csv')).as_posix()}' (header)")
    con.close()
    print(f"built {db_path} as of {as_of}; marts: {', '.join(marts)}")
    return as_of

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default=ROOT / "data")
    ap.add_argument("--db", default=ROOT / "driftline.duckdb")
    ap.add_argument("--out", default=ROOT / "output")
    a = ap.parse_args()
    build(a.data, pathlib.Path(a.db), pathlib.Path(a.out))
