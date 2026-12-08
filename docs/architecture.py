"""SmartGrid on Snowflake + dbt – architecture as code.
    pip install diagrams  (needs Graphviz: brew install graphviz)
    python docs/architecture.py  →  docs/architecture.png
"""
from pathlib import Path

from diagrams import Cluster, Diagram, Edge
from diagrams.generic.storage import Storage
from diagrams.onprem.analytics import Dbt
from diagrams.onprem.ci import GithubActions
from diagrams.onprem.client import Client, Users
from diagrams.onprem.security import Trivy
from diagrams.programming.language import Python
from diagrams.saas.analytics import Snowflake

OUT = str(Path(__file__).with_name("architecture"))
graph = {"pad": "0.6", "nodesep": "0.55", "ranksep": "1.0", "fontsize": "22", "splines": "ortho"}
lbl = {"fontsize": "11", "fontcolor": "#555555"}

with Diagram("SmartGrid on Snowflake + dbt – Zero-Leakage Analytics & Battery Optimization",
             filename=OUT, show=False, direction="LR", graph_attr=graph,
             node_attr={"fontsize": "12"}, outformat="png"):

    with Cluster("On-prem / Laptop  (raw PII never leaves)", graph_attr={"bgcolor": "#FFF4E5"}):
        gen = Python("data_gen\nmeters · prices ·\nbatteries · PII")
        masker = Python("localmask_edge\nkeyed-HMAC tokens\n(key stays local)")
        audit = Trivy("zero-leakage\naudit")
        csv = Storage("tokenized CSVs")
        gen >> masker >> csv
        csv >> Edge(label="scan", style="dotted", **lbl) >> audit

    with Cluster("Snowflake  (si73988 · eu-central-2)", graph_attr={"bgcolor": "#EAF6FD"}):
        with Cluster("SMARTGRID_RAW.GRID", graph_attr={"bgcolor": "#FFFFFF"}):
            stage = Snowflake("@landing\nPUT + COPY INTO")
            raw = Snowflake("raw tables\nappend-only +\n_loaded_at")
            stage >> raw

        with Cluster("dbt  (SG_TRANSFORM_WH)", graph_attr={"bgcolor": "#FCEFE9"}):
            stg = Dbt("staging\nlatest-version dedup ·\nis_token · no_pii_patterns")
            asof = Dbt("int_meter_interval_cost\nASOF JOIN prices")
            snap = Dbt("snap_meters\nSCD2 (check)")
            with Cluster("core", graph_attr={"bgcolor": "#FFFFFF"}):
                dims = Dbt("dim_site · dim_meter\ndim_battery · dim_date")
                fmh = Dbt("fct_meter_hourly\nincremental MERGE")
                fsh = Dbt("fct_site_hourly\ncontract · RANGE windows")
            with Cluster("energy & quality marts", graph_attr={"bgcolor": "#FFFFFF"}):
                base = Dbt("dispatch baseline\n(SQL rule)")
                opt = Python("dispatch optimal\nSnowpark Python\nLP · scipy HiGHS")
                value = Dbt("optimization value\noptimal vs baseline")
                dq = Dbt("peaks · meter DQ\nscorecard")

            stg >> asof >> fmh >> fsh
            stg >> snap >> dims
            dims >> base >> value
            dims >> opt >> value
            fsh >> dq

        dt = Snowflake("Dynamic Table\ndt_site_load_live\ntarget_lag 30 min")
        gov = Snowflake("Governance\ntag-based masking ·\nrow access by region")

    with Cluster("Consumers", graph_attr={"bgcolor": "#F3EEFB"}):
        bi = Client("Snowsight / Qlik\ndashboards")
        users = Users("regional analysts")
        bi >> users

    gha = GithubActions("GitHub Actions\nSlim CI · CD · docs")

    csv >> Edge(label="tokenized only", color="darkgreen", **lbl) >> stage
    raw >> stg
    raw >> Edge(label="auto refresh", style="dashed", **lbl) >> dt
    value >> bi
    dq >> bi
    dt >> Edge(label="live ops", style="dashed", **lbl) >> bi
    gov >> Edge(label="mask customer_id · filter rows", style="dotted", color="purple", **lbl) >> dims
    gha >> Edge(label="dbt build", style="dotted", color="gray", **lbl) >> stg
