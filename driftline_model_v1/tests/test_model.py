"""Tests run against a fresh build. `pytest -q` from the project folder."""
import csv, pathlib, shutil, sys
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


def test_test_orders_on_real_emails_are_caught_across_the_utc_date_line(con):
    """Recharge writes UTC with no offset; Shopify writes shop time with its offset. Test
    subscription 147726263 was created 2024-12-30 01:31 UTC for order #2468, placed
    2024-12-29 20:36 -0500 (01:36 UTC), so the test window must be compared in UTC. Every
    real-email "Test Order" subscription must have its own order (placed within an hour of it,
    in UTC) flagged, and none may be revenue. Some emails carry several test subscriptions, so
    each subscription is checked against its own order, not just any flagged order on the email."""
    missed = one(con, """select count(*) from dim_subscription s
        where s.cancellation_reason = 'Test Order' and s.email not like '%@driftline.example'
          and not exists (select 1 from fct_order_line o where o.email = s.email and o.is_test
            and timezone('UTC', strptime(o.created_at_raw, '%Y-%m-%d %H:%M:%S %z'))
                between s.created_at - interval 1 hour and s.created_at + interval 1 hour)""")
    assert missed == 0
    leaked = "('#2468', '#9171', '#9953', '#17030', '#18544')"  # evening orders missed by local dates
    assert one(con, f"select count(distinct order_name) from fct_order_line where is_test and order_name in {leaked}") == 5
    assert one(con, f"""select count(*) from fct_revenue_recognised
        where order_id in (select order_id from fct_order_line where order_name in {leaked})""") == 0


def test_status_reflects_the_latest_subscription(con):
    """A customer's status says how their latest subscription ended. Expired plans have no
    cancelled_at, so they must not lose to an older cancellation: ao*** cancelled a Monthly plan
    in 2024, then completed a 12-Month plan (431084545), which must read term_ended."""
    wrong = one(con, """
        with latest as (select email, end_type from dim_subscription
                        where not is_gift and not is_test and status <> 'ACTIVE'
                        qualify row_number() over (partition by email order by created_at desc) = 1)
        select count(*) from mart_customer_cohort c join latest l on l.email = c.customer_key
        where not c.has_active_sub and c.status <> l.end_type""")
    assert wrong == 0
    assert one(con, """select status from mart_customer_cohort where customer_key =
        (select email from dim_subscription where subscription_id = '431084545')""") == "term_ended"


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
PULL = "2026-11-03"  # each pull lives in data/<pull date>/


def _rewrite_order(src, dst, name, change):
    """Copy an orders export from src to dst, applying change(row, col) to the rows of one order."""
    with open(src, newline="", encoding="utf-8-sig") as fh:
        rows = list(csv.reader(fh))
    col = {n: i for i, n in enumerate(rows[0])}
    hit = [r for r in rows[1:] if r[col["Name"]] == name]
    assert hit, f"{name} not in {src.name}"
    for r in hit:
        change(r, col)
    with open(dst, "w", newline="", encoding="utf-8") as fh:
        csv.writer(fh).writerows(rows)


def _ship_24196(row, col):
    """#24196 is paid but unfulfilled on 3 Nov; this is how it looks once it has shipped on 10 Nov."""
    row[col["Lineitem fulfillment status"]] = "fulfilled"
    if row[col["Financial Status"]]:  # header row of the order
        assert row[col["Fulfillment Status"]] == "unfulfilled"
        row[col["Fulfillment Status"]] = "fulfilled"
        row[col["Fulfilled at"]] = "2026-11-10 10:15:00 -0500"


def test_rebuild_is_idempotent_with_extra_overlapping_files(tmp_path):
    """A new pull that re-sends rows already seen (overlapping file) must not change numbers."""
    data = tmp_path / "data"
    shutil.copytree(ROOT / "data", data)
    shop, rc = data / PULL / "shopify", data / PULL / "rechargeapps"
    shutil.copy(shop / "orders_export_4.csv", shop / "orders_export_5.csv")
    shutil.copy(next(rc.glob("charges_processed-2026.11.03-16_07*.csv")),
                rc / "charges_processed-2026.11.03-99_99_99-copy.csv")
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
    shop = data / PULL / "shopify"
    shutil.copy(shop / "transactions_export_1.csv", shop / "transactions_export_2.csv")
    build(data, tmp_path / "x.duckdb", tmp_path / "out")
    c = duckdb.connect(str(tmp_path / "x.duckdb"), read_only=True)
    assert one(c, "select count(*) from stg_shopify_transactions") == \
        one(con, "select count(*) from stg_shopify_transactions")
    cash = "select month, currency, sales_collected, refunds_paid from mart_revenue_reconciliation order by all"
    assert c.execute(cash).fetchall() == con.execute(cash).fetchall()
    c.close()


def test_newer_pull_wins_for_an_order_exported_twice(con, tmp_path):
    """Shopify reuses the names orders_export_1..4 every month, so an order re-exported in a later
    pull must take the later pull's version, not the alphabetically first file. The 1 Dec pull
    re-exports everything, and in it #24196 has shipped (10 Nov), so it must become November
    revenue. Every other source is re-exported unchanged and must still count once."""
    data = tmp_path / "data"
    shutil.copytree(ROOT / "data", data)
    later = data / "2026-12-01"
    shutil.copytree(data / PULL, later)
    _rewrite_order(data / PULL / "shopify" / "orders_export_1.csv",
                   later / "shopify" / "orders_export_1.csv", "#24196", _ship_24196)

    build(data, tmp_path / "x.duckdb", tmp_path / "out")
    c = duckdb.connect(str(tmp_path / "x.duckdb"), read_only=True)
    assert one(c, "select max(fulfilled_month) from fct_order_line where order_name='#24196'") == "2026-11"
    assert one(c, "select max(pull_date) from fct_order_line where order_name='#24196'") == "2026-12-01"
    for table in ["stg_shopify_order_lines", "stg_shopify_transactions", "stg_shopify_customers",
                  "stg_recharge_charges", "stg_recharge_charge_errors", "stg_recharge_subscriptions",
                  "stg_recharge_customers", "dim_customer"]:
        assert one(c, f"select count(*) from {table}") == one(con, f"select count(*) from {table}"), table
    assert float(one(c, "select daniel_cash_basis from mart_revenue_bridge where month='2026-09' and currency='CAD'")) \
        == pytest.approx(27903.25, abs=0.005)
    c.close()


def test_differing_copies_of_an_order_inside_one_pull_stop_the_build(tmp_path):
    """Inside one pull, overlapping files must hold identical copies of an order. If they differ
    there is no way to tell which is right, so the build must fail and name the order."""
    data = tmp_path / "data"
    shutil.copytree(ROOT / "data", data)
    shop = data / PULL / "shopify"
    _rewrite_order(shop / "orders_export_1.csv", shop / "orders_export_5.csv", "#24196", _ship_24196)
    with pytest.raises(duckdb.Error, match=r"differ between files of the same pull.*2026-11-03 #24196"):
        build(data, tmp_path / "x.duckdb", tmp_path / "out")


def test_export_outside_a_dated_folder_stops_the_build(tmp_path):
    """Latest-pull-wins needs every file's pull date, so a file outside data/YYYY-MM-DD/ must fail."""
    data = tmp_path / "data"
    shutil.copytree(ROOT / "data", data)
    shutil.copytree(data / PULL / "shopify", data / "december" / "shopify")
    with pytest.raises(duckdb.Error, match="not in a data/YYYY-MM-DD/ folder"):
        build(data, tmp_path / "x.duckdb", tmp_path / "out")
