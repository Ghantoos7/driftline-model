"""Tests run against a fresh build. `pytest -q` from the project folder."""
import pathlib, shutil, sys
import duckdb, pytest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from run import build  # noqa: E402


@pytest.fixture(scope="session")
def con(tmp_path_factory):
    d = tmp_path_factory.mktemp("build")
    build(ROOT / "data", d / "t.duckdb", d / "out")
    c = duckdb.connect(str(d / "t.duckdb"), read_only=True)
    yield c
    c.close()


def one(con, sql):
    return con.execute(sql).fetchall()[0][0]


# --- reconciliation -------------------------------------------------------
def test_ties_to_daniel_september_cad(con):
    v = one(con, "select daniel_cash_basis from mart_revenue_bridge where month='2026-09' and currency='CAD'")
    assert float(v) == pytest.approx(27903.25, abs=0.005)


def test_bridge_has_no_unexplained_residual(con):
    assert one(con, "select max(abs(other)) from mart_revenue_bridge_check") < 0.01


def test_line_net_sums_to_order_subtotal(con):
    assert one(con, """select count(*) from (select order_id, any_value(subtotal) s, sum(line_net) n
        from fct_order_line group by 1) where abs(s - n) > 0.01""") == 0


def test_gift_spread_conserves_revenue(con):
    src = one(con, """select sum(line_net - line_refund_ex_tax) from fct_order_line
        where not is_test and fulfilled_month is not null and line_type <> 'gift_card'""")
    out = one(con, "select sum(net_revenue) from fct_revenue_recognised")
    assert float(out) == pytest.approx(float(src), abs=1.0)


def test_recharge_charges_match_shopify_order_totals(con):
    bad = one(con, """select count(*) from stg_recharge_charges ch
        join (select order_id, any_value(total) t from fct_order_line group by 1) o
          on o.order_id = ch.external_order_id where abs(o.t - ch.total_price) > 0.01""")
    assert bad == 0


# --- grain / dedup --------------------------------------------------------
def test_order_line_grain_unique(con):
    assert one(con, "select count(*) - count(distinct (order_id, line_number)) from fct_order_line") == 0


def test_overlapping_order_files_deduplicated(con):
    # orders appear in two export files; each order must have one header
    assert one(con, "select count(distinct order_id) from fct_order_line") == \
        one(con, "select count(distinct order_name) from fct_order_line")


def test_charge_pulls_deduplicated_latest_wins(con):
    assert one(con, "select count(*) - count(distinct charge_id) from stg_recharge_charges") == 0
    # charges refunded after the 15 Oct pull must show the 3 Nov status
    assert one(con, "select count(*) from stg_recharge_charges where pull_id like '2026.10.15%'") == 0


def test_customer_month_unique(con):
    assert one(con, "select count(*) - count(distinct (customer_key, currency, month)) from fct_customer_month") == 0


# --- definitions -----------------------------------------------------------
def test_test_accounts_excluded(con):
    assert one(con, "select count(*) from mart_customer_cohort where customer_key like '%@driftline.example'") == 0
    assert one(con, "select count(*) from fct_revenue_recognised where customer_key like '%@driftline.example'") == 0


def test_gift_cards_not_revenue(con):
    assert one(con, "select count(*) from fct_revenue_recognised where line_type = 'gift_card'") == 0


def test_subscription_lines_have_plan_and_box(con):
    assert one(con, "select count(*) from fct_order_line where line_type='subscription' and plan is null") == 0
    missing = one(con, "select avg((box is null)::int) from fct_order_line where line_type='subscription'")
    assert missing < 0.01


def test_nrr_month0_is_one_and_no_future_months(con):
    assert one(con, "select count(*) from mart_nrr_cohort where months_since=0 and nrr_vs_m0 <> 1") == 0
    assert one(con, "select max(month) from mart_nrr_cohort") < one(con, "select max(created_month) from stg_shopify_order_lines")


def test_retention_rates_bounded(con):
    assert one(con, "select count(*) from mart_box_retention where retained_customers > eligible_customers") == 0


# --- next month's pull ----------------------------------------------------
def test_rebuild_is_idempotent_with_extra_overlapping_files(tmp_path):
    """A new pull that re-sends rows already seen (overlapping file) must not change numbers."""
    data = tmp_path / "data"
    shutil.copytree(ROOT / "data", data)
    shutil.copy(data / "shopify" / "orders_export_4.csv", data / "shopify" / "orders_export_5.csv")
    shutil.copy(next((data / "rechargeapps").glob("charges_processed-2026.11.03-16_07*.csv")),
                data / "rechargeapps" / "charges_processed-2026.11.03-99_99_99-copy.csv")
    build(data, tmp_path / "x.duckdb", tmp_path / "out")
    c = duckdb.connect(str(tmp_path / "x.duckdb"), read_only=True)
    assert float(one(c, "select daniel_cash_basis from mart_revenue_bridge where month='2026-09' and currency='CAD'")) \
        == pytest.approx(27903.25, abs=0.005)
    assert one(c, "select count(*) - count(distinct (order_id, line_number)) from fct_order_line") == 0


def test_overlapping_transaction_files_do_not_double_count_cash(con, tmp_path):
    """Shopify splits exports into overlapping files (the orders export already arrives that way).
    A transaction exported twice must be counted once: every month, sales and refunds."""
    data = tmp_path / "data"
    shutil.copytree(ROOT / "data", data)
    shutil.copy(data / "shopify" / "transactions_export_1.csv", data / "shopify" / "transactions_export_2.csv")
    build(data, tmp_path / "x.duckdb", tmp_path / "out")
    c = duckdb.connect(str(tmp_path / "x.duckdb"), read_only=True)
    assert one(c, "select count(*) from stg_shopify_transactions") == \
        one(con, "select count(*) from stg_shopify_transactions")
    cash = "select month, currency, sales_collected, refunds_paid from mart_revenue_reconciliation order by all"
    assert c.execute(cash).fetchall() == con.execute(cash).fetchall()
    c.close()
