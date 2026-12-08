"""SmartGrid Ops & Battery Value – Streamlit in Snowflake.

Reads only dbt marts. Runs with owner's rights (SG_TRANSFORMER): PII stays tag-masked; region filter is a UI filter, not the row access policy.
Deploy:  cd dashboard && snow streamlit deploy --replace
"""
import altair as alt
import pandas as pd
import streamlit as st
from snowflake.snowpark.context import get_active_session

st.set_page_config(page_title="SmartGrid", layout="wide")
session = get_active_session()

# ---------------------------------------------------------------- environment
ENVS = {"prod": "", "dev (dbt_shay)": "DBT_SHAY_"}
env = st.sidebar.radio("Environment", list(ENVS), help="prod = built by CD; dev = your dbt_shay schemas")
P = ENVS[env]
ENERGY, CORE, QUALITY = f"SMARTGRID.{P}ENERGY", f"SMARTGRID.{P}CORE", f"SMARTGRID.{P}QUALITY"


@st.cache_data(ttl=600, show_spinner=False)
def q(sql: str) -> pd.DataFrame:
    df = session.sql(sql).to_pandas()
    df.columns = [c.lower() for c in df.columns]
    return df


try:
    regions = q(f"select distinct region from {CORE}.dim_site order by 1")["region"].tolist()
except Exception as e:  # schema not built yet in this environment
    st.error(f"Can't read {CORE}: run dbt build for '{env}' first.\n\n{e}")
    st.stop()

sel_regions = st.sidebar.multiselect("Region", regions, default=regions)
if not sel_regions:
    st.stop()
rlist = ", ".join(f"'{r}'" for r in sel_regions)

st.title("⚡ SmartGrid – operations & battery value")
tab_val, tab_ops, tab_dq = st.tabs(["Battery optimization value", "Grid load & peaks", "Data quality"])

# ---------------------------------------------------------------- 1. battery value
with tab_val:
    v = q(f"select * from {ENERGY}.mart_battery_optimization_value where region in ({rlist})")
    if v.empty:
        st.info("No battery data for the selected regions.")
    else:
        feas = v[v.baseline_soc_feasible]
        c1, c2, c3, c4 = st.columns(4)
        c1.metric("Optimal P&L (LP)", f"${v.optimal_usd.sum():,.0f}")
        c2.metric("Rule-of-thumb P&L", f"${v.baseline_usd.sum():,.0f}")
        c3.metric("Uplift", f"${v.uplift_usd.sum():,.0f}",
                  f"{v.uplift_usd.sum() / abs(v.baseline_usd.sum()) * 100:,.1f}%" if v.baseline_usd.sum() else None)
        c4.metric("Baseline physically feasible", f"{len(feas)}/{len(v)} days")
        st.caption("The baseline assumes the battery can absorb its full usable band from a 50% start. "
                   "Where it can't, its P&L is overstated – the LP number is the honest one.")

        daily = (v.groupby("price_date", as_index=False)[["optimal_usd", "baseline_usd"]].sum()
                 .melt("price_date", var_name="schedule", value_name="usd"))
        daily["schedule"] = daily.schedule.map({"optimal_usd": "Optimal (LP)", "baseline_usd": "Rule of thumb"})
        st.altair_chart(
            alt.Chart(daily).mark_line(point=True).encode(
                x=alt.X("price_date:T", title=None), y=alt.Y("usd:Q", title="Daily P&L (USD)"),
                color=alt.Color("schedule:N", title=None, legend=alt.Legend(orient="top")),
                tooltip=["price_date:T", "schedule:N", alt.Tooltip("usd:Q", format=",.0f")]),
            use_container_width=True)

        by_bat = v.groupby(["battery_id", "region"], as_index=False).agg(
            optimal_usd=("optimal_usd", "sum"), baseline_usd=("baseline_usd", "sum"),
            uplift_usd=("uplift_usd", "sum"), days=("price_date", "nunique"))
        st.subheader("By battery")
        st.dataframe(by_bat.sort_values("uplift_usd", ascending=False), hide_index=True, use_container_width=True)

        st.subheader("One battery-day: LP dispatch vs price")
        b = st.selectbox("Battery", sorted(v.battery_id.unique()))
        d = st.selectbox("Day", sorted(v[v.battery_id == b].price_date.unique(), reverse=True))
        h = q(f"""select hour_of_day, price_usd_mwh, discharge_mwh - charge_mwh as net_mwh, soc_pct
                  from {ENERGY}.fct_battery_dispatch_optimal
                  where battery_id = '{b}' and price_date = '{d}' order by hour_of_day""")
        base = alt.Chart(h).encode(x=alt.X("hour_of_day:O", title="Hour"))
        bars = base.mark_bar().encode(
            y=alt.Y("net_mwh:Q", title="Discharge (+) / charge (−) MWh"),
            color=alt.condition("datum.net_mwh > 0", alt.value("#2a9d8f"), alt.value("#e76f51")))
        price = base.mark_line(color="#264653", point=True).encode(y=alt.Y("price_usd_mwh:Q", title="Price USD/MWh"))
        st.altair_chart(alt.layer(bars, price).resolve_scale(y="independent"), use_container_width=True)

# ---------------------------------------------------------------- 2. ops
with tab_ops:
    p = q(f"select * from {ENERGY}.mart_site_daily_peak where region in ({rlist})")
    c1, c2, c3 = st.columns(3)
    c1.metric("Sites", p.site_id.nunique())
    c2.metric("Max peak utilization", f"{p.peak_utilization_pct.max():.2f}%")
    c3.metric("Solar export intervals", f"{int(p.export_intervals.sum()):,}")
    st.altair_chart(
        alt.Chart(p).mark_line().encode(
            x=alt.X("event_date:T", title=None), y=alt.Y("peak_net_kw:Q", title="Daily 15-min peak net load (kW)"),
            color=alt.Color("site_id:N", title="Site"), tooltip=["site_id", "event_date:T", "peak_net_kw", "peak_hour"]),
        use_container_width=True)
    st.altair_chart(
        alt.Chart(p).mark_rect().encode(
            x=alt.X("peak_hour:O", title="Hour of daily peak"), y=alt.Y("site_id:N", title=None),
            color=alt.Color("count():Q", title="Days", scale=alt.Scale(scheme="blues"))),
        use_container_width=True)

    st.subheader("Live site load (Dynamic Table, last 48h of data)")
    live = q(f"""select l.* from {CORE}.dt_site_load_live l
                 join {CORE}.dim_site s using (site_id)
                 where s.region in ({rlist})
                 qualify event_ts >= max(event_ts) over () - interval '48 hours'""")
    st.altair_chart(
        alt.Chart(live).mark_area(opacity=0.6).encode(
            x=alt.X("event_ts:T", title=None), y=alt.Y("site_net_kw:Q", title="Net kW", stack=True),
            color=alt.Color("site_id:N", title="Site")),
        use_container_width=True)

# ---------------------------------------------------------------- 3. data quality
with tab_dq:
    dq = q(f"""select m.* from {QUALITY}.mart_meter_data_quality_daily m
               join {CORE}.dim_site s using (site_id) where s.region in ({rlist})""")
    counts = dq.dq_status.value_counts()
    c1, c2, c3 = st.columns(3)
    c1.metric("🟢 Green meter-days", int(counts.get("GREEN", 0)))
    c2.metric("🟠 Amber", int(counts.get("AMBER", 0)))
    c3.metric("🔴 Red", int(counts.get("RED", 0)))
    trend = dq.groupby(["event_date", "dq_status"], as_index=False).size()
    st.altair_chart(
        alt.Chart(trend).mark_bar().encode(
            x=alt.X("event_date:T", title=None), y=alt.Y("size:Q", title="Meter-days"),
            color=alt.Color("dq_status:N", title=None,
                            scale=alt.Scale(domain=["GREEN", "AMBER", "RED"], range=["#2a9d8f", "#f4a261", "#e63946"]))),
        use_container_width=True)
    st.subheader("Worst meter-days")
    st.dataframe(dq[dq.dq_status != "GREEN"].sort_values(["dq_status", "completeness_ratio"], ascending=[False, True]).head(50),
                 hide_index=True, use_container_width=True)
