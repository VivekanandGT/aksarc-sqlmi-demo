"""TC-13..TC-22: app deployment, HTTPS, Entra sign-in redirect, API key."""
import socket
import ssl

from helpers import kubectl_json, sql, svc_ip


def test_tc13_three_replicas_ready(cfg):
    dep = kubectl_json("get", "deploy", "demoapp", "-n", cfg["app"]["namespace"])
    assert dep["status"].get("readyReplicas", 0) == int(cfg["app"]["replicas"])


def test_tc14_replicas_spread_across_nodes(cfg):
    pods = kubectl_json("get", "pods", "-n", cfg["app"]["namespace"], "-l", "app=demoapp")["items"]
    nodes = {p["spec"]["nodeName"] for p in pods if p["status"]["phase"] == "Running"}
    assert len(nodes) == int(cfg["app"]["replicas"]), f"pods share nodes: {nodes}"


def test_tc15_service_ip(cfg):
    assert svc_ip("demoapp", cfg["app"]["namespace"]) == cfg["app"]["lb_ip"]


def test_tc16_dns_resolves(cfg):
    assert socket.gethostbyname(cfg["app"]["hostname"]) == cfg["app"]["lb_ip"]


def test_tc17_tls_certificate_matches_hostname(cfg, ca_bundle):
    ctx = ssl.create_default_context(cafile=ca_bundle)
    with socket.create_connection((cfg["app"]["lb_ip"], 443), timeout=10) as raw:
        with ctx.wrap_socket(raw, server_hostname=cfg["app"]["hostname"]) as tls:
            assert tls.version() in ("TLSv1.2", "TLSv1.3")


def test_tc18_health_endpoint(http, base_url):
    r = http.get(f"{base_url}/healthz", timeout=10)
    assert r.status_code == 200


def test_tc19_home_redirects_to_entra(http, base_url, cfg):
    r = http.get(base_url, allow_redirects=False, timeout=10)
    assert r.status_code in (301, 302)
    assert "login.microsoftonline.com" in r.headers["Location"]
    assert cfg["azure"]["tenant_id"] in r.headers["Location"]


def test_tc20_api_rejects_missing_key(http, base_url):
    assert http.get(f"{base_url}/api/customers", timeout=10).status_code == 401


def test_tc21_api_rejects_wrong_key(http, base_url):
    r = http.get(f"{base_url}/api/customers", headers={"x-api-key": "wrong"}, timeout=10)
    assert r.status_code == 401


def test_tc22_api_returns_same_rows_as_database(http, base_url, api_key, cfg, sql_primary, sql_app_pw):
    r = http.get(f"{base_url}/api/customers", headers={"x-api-key": api_key}, timeout=30)
    assert r.status_code == 200
    data = r.json()
    db_count = int(sql("SELECT COUNT(*) FROM SalesLT.Customer", sql_primary, "demoapp", sql_app_pw,
                       cfg["sqlmi"]["database"])[0])
    assert len(data) == db_count
    assert {"customerID", "firstName", "lastName", "companyName"} <= set(data[0])
