"""TC-30..TC-33: disruptive business-continuity tests. Run with:  pytest -m resilience
Each test keeps probing the app while it breaks something, and records availability."""
import threading
import time
import uuid

import pytest

from helpers import kubectl, kubectl_json, sql, wait_until

pytestmark = pytest.mark.resilience


class Prober:
    """Calls /healthz every 0.5 s in the background and counts failures."""

    def __init__(self, http, url):
        self.http, self.url = http, url
        self.ok = self.fail = 0
        self._stop = threading.Event()
        self._t = threading.Thread(target=self._loop, daemon=True)

    def _loop(self):
        while not self._stop.is_set():
            try:
                good = self.http.get(self.url, timeout=3).status_code == 200
            except Exception:  # noqa: BLE001
                good = False
            self.ok, self.fail = self.ok + good, self.fail + (not good)
            time.sleep(0.5)

    def __enter__(self):
        self._t.start()
        return self

    def __exit__(self, *exc):
        self._stop.set()
        self._t.join()

    @property
    def availability(self):
        total = self.ok + self.fail
        return 100.0 * self.ok / total if total else 0.0


def _app_pods(cfg):
    return kubectl_json("get", "pods", "-n", cfg["app"]["namespace"], "-l", "app=demoapp")["items"]


def _ready_count(cfg):
    dep = kubectl_json("get", "deploy", "demoapp", "-n", cfg["app"]["namespace"])
    return dep["status"].get("readyReplicas", 0)


def test_tc30_app_pod_loss(cfg, http, base_url):
    victim = _app_pods(cfg)[0]["metadata"]["name"]
    with Prober(http, f"{base_url}/healthz") as p:
        kubectl("delete", "pod", victim, "-n", cfg["app"]["namespace"], "--wait=false")
        wait_until(lambda: _ready_count(cfg) == int(cfg["app"]["replicas"]), 180, what="3 ready replicas")
        time.sleep(5)
    print(f"availability during pod loss: {p.availability:.1f}% ({p.fail} failed probes)")
    assert p.availability >= 98.0


def test_tc31_sql_primary_failover(cfg, http, base_url, sql_primary, sql_admin_pw, sql_app_pw):
    ns, db, admin = cfg["arc_data"]["namespace"], cfg["sqlmi"]["database"], cfg["sqlmi"]["admin_login"]
    old_primary = sql("SELECT @@SERVERNAME", sql_primary, admin, sql_admin_pw)[0]
    tag = f"failover-{uuid.uuid4().hex[:8]}"
    sql(f"INSERT INTO SalesLT.Customer (FirstName, LastName, PasswordHash, PasswordSalt) VALUES ('Before','{tag}','x','x')",
        sql_primary, "demoapp", sql_app_pw, db)

    start = time.time()
    with Prober(http, f"{base_url}/healthz") as p:
        kubectl("delete", "pod", old_primary, "-n", ns, "--wait=false")

        def write_ok():
            sql(f"UPDATE SalesLT.Customer SET CompanyName='After' WHERE LastName='{tag}'",
                sql_primary, "demoapp", sql_app_pw, db, timeout=30)
            return True

        wait_until(write_ok, 300, interval_s=3, what="writes after failover")
        rto = time.time() - start
        new_primary = sql("SELECT @@SERVERNAME", sql_primary, admin, sql_admin_pw)[0]

    print(f"old primary {old_primary} -> new primary {new_primary}; writes back after {rto:.0f}s; "
          f"app availability {p.availability:.1f}%")
    assert new_primary != old_primary
    assert sql(f"SELECT CompanyName FROM SalesLT.Customer WHERE LastName='{tag}'",
               sql_primary, "demoapp", sql_app_pw, db) == ["After"], "row written before failover was lost"
    assert rto < 180
    sql(f"DELETE FROM SalesLT.Customer WHERE LastName='{tag}'", sql_primary, "demoapp", sql_app_pw, db)

    wait_until(lambda: kubectl("get", "sqlmi", cfg["sqlmi"]["name"], "-n", ns,
                               "-o", "jsonpath={.status.state}") == "Ready", 600, 10, "SQL MI Ready again")


def test_tc32_worker_node_loss(cfg, http, base_url):
    node = _app_pods(cfg)[0]["spec"]["nodeName"]
    try:
        with Prober(http, f"{base_url}/healthz") as p:
            kubectl("drain", node, "--ignore-daemonsets", "--delete-emptydir-data", "--timeout=10m", timeout=700)
            time.sleep(30)
        print(f"drained {node}; availability {p.availability:.1f}% ({p.fail} failed probes)")
        assert p.availability >= 95.0
    finally:
        kubectl("uncordon", node)
    wait_until(lambda: _ready_count(cfg) == int(cfg["app"]["replicas"]), 600, 10, "app back to full strength")
    wait_until(lambda: kubectl("get", "sqlmi", cfg["sqlmi"]["name"], "-n", cfg["arc_data"]["namespace"],
                               "-o", "jsonpath={.status.state}") == "Ready", 900, 15, "SQL MI Ready again")


def test_tc33_rolling_restart_zero_downtime(cfg, http, base_url):
    with Prober(http, f"{base_url}/healthz") as p:
        kubectl("rollout", "restart", "deploy/demoapp", "-n", cfg["app"]["namespace"])
        kubectl("rollout", "status", "deploy/demoapp", "-n", cfg["app"]["namespace"], "--timeout=10m", timeout=700)
    print(f"availability during rolling restart: {p.availability:.1f}%")
    assert p.availability >= 98.0
