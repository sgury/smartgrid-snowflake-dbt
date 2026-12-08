"""
Optimal battery dispatch – a linear program solved INSIDE Snowflake (Snowpark Python model).

Per battery and day (24 hourly steps), decision variables (MWh, grid side):
    c_t  charge      0 <= c_t <= max_charge_mw
    d_t  discharge   0 <= d_t <= max_discharge_mw
    s_t  stored energy (state of charge)
Physics:
    s_t = s_{t-1} + eta * c_t - d_t / eta            eta = sqrt(round_trip_efficiency)
    min_soc * cap <= s_t <= max_soc * cap
    s_0 = initial_soc * cap ,  s_24 >= s_0             (daily cycle – no free energy at day end)
Objective:
    maximize  sum_t  price_t * (d_t - c_t) - degradation_cost * d_t

LP (not MILP) is enough: with eta < 1, charging and discharging in the same hour always loses
money, so the optimum never does both – no binary variables needed. Solved with HiGHS via scipy.
Compare with fct_battery_dispatch_baseline in mart_battery_optimization_value.
"""
import numpy as np
import pandas as pd


def solve_day(prices, cap, p_ch, p_dis, rte, soc_min, soc_max, soc_init, deg):
    from scipy.optimize import linprog

    n = len(prices)
    eta = rte ** 0.5
    s0 = soc_init * cap
    # variable vector x = [c_1..c_n, d_1..d_n, s_1..s_n]
    cost = np.concatenate([np.asarray(prices, float),               # charging costs money
                           -(np.asarray(prices, float) - deg),       # discharging earns price - degradation
                           np.zeros(n)])
    a_eq = np.zeros((n, 3 * n))
    b_eq = np.zeros(n)
    for t in range(n):
        a_eq[t, 2 * n + t] = 1.0            # s_t
        if t > 0:
            a_eq[t, 2 * n + t - 1] = -1.0   # - s_{t-1}
        a_eq[t, t] = -eta                   # - eta * c_t
        a_eq[t, n + t] = 1.0 / eta          # + d_t / eta
        b_eq[t] = s0 if t == 0 else 0.0
    # end-of-day state >= start-of-day state   →   -s_n <= -s0
    a_ub = np.zeros((1, 3 * n))
    a_ub[0, 3 * n - 1] = -1.0
    b_ub = np.array([-s0])
    bounds = [(0, p_ch)] * n + [(0, p_dis)] * n + [(soc_min * cap, soc_max * cap)] * n

    res = linprog(cost, A_ub=a_ub, b_ub=b_ub, A_eq=a_eq, b_eq=b_eq, bounds=bounds, method="highs")
    if not res.success:
        return None, res.message
    x = res.x
    return (x[:n], x[n:2 * n], x[2 * n:]), "optimal"


def model(dbt, session):
    dbt.config(
        materialized="table",
        packages=["numpy", "pandas", "scipy"],
        python_version="3.11",
    )

    bat = dbt.ref("dim_battery").to_pandas()
    px = dbt.ref("stg_market__prices_hourly").to_pandas()
    bat.columns = [c.lower() for c in bat.columns]
    px.columns = [c.lower() for c in px.columns]
    px = px.sort_values("hour_ts")

    rows = []
    for _, b in bat.iterrows():
        for day, day_px in px.groupby("price_date"):
            day_px = day_px.sort_values("hour_ts")
            sol, status = solve_day(
                day_px["price_usd_mwh"].to_numpy(),
                float(b.capacity_mwh), float(b.max_charge_mw), float(b.max_discharge_mw),
                float(b.round_trip_efficiency), float(b.min_soc_pct), float(b.max_soc_pct),
                float(b.initial_soc_pct), float(b.degradation_cost_usd_per_mwh),
            )
            if sol is None:
                continue
            c, d, s = sol
            for i, (_, h) in enumerate(day_px.iterrows()):
                ci, di = max(0.0, round(float(c[i]), 4)), max(0.0, round(float(d[i]), 4))  # clip solver -0.0
                rows.append({
                    "BATTERY_ID": b.battery_id,
                    "SITE_ID": b.site_id,
                    "HOUR_TS": h.hour_ts,
                    "PRICE_DATE": day,
                    "HOUR_OF_DAY": int(h.hour_of_day),
                    "PRICE_USD_MWH": float(h.price_usd_mwh),
                    "ACTION": "CHARGE" if ci > 1e-6 else ("DISCHARGE" if di > 1e-6 else "IDLE"),
                    "CHARGE_MWH": ci,
                    "DISCHARGE_MWH": di,
                    "SOC_MWH": round(float(s[i]), 4),
                    "SOC_PCT": round(float(s[i]) / float(b.capacity_mwh), 4),
                    "CASHFLOW_USD": round(float(h.price_usd_mwh) * (di - ci)
                                          - float(b.degradation_cost_usd_per_mwh) * di, 2),
                    "SOLVER_STATUS": status,
                })
    return pd.DataFrame(rows)
