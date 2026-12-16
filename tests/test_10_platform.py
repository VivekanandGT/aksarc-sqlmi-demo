"""TC-01..TC-04: cluster and platform."""
from helpers import kubectl, kubectl_json


def _ready(node):
    return any(c["type"] == "Ready" and c["status"] == "True" for c in node["status"]["conditions"])


def test_tc01_all_nodes_ready(cfg):
    nodes = kubectl_json("get", "nodes")["items"]
    expected = int(cfg["aks"]["control_plane_count"]) + int(cfg["aks"]["node_count"])
    assert len(nodes) == expected, f"expected {expected} nodes, found {len(nodes)}"
    not_ready = [n["metadata"]["name"] for n in nodes if not _ready(n)]
    assert not not_ready, f"nodes not Ready: {not_ready}"


def test_tc02_worker_count(cfg):
    nodes = kubectl_json("get", "nodes")["items"]
    workers = [n for n in nodes if "node-role.kubernetes.io/control-plane" not in n["metadata"].get("labels", {})]
    assert len(workers) >= int(cfg["aks"]["node_count"])


def test_tc03_metallb_pool(cfg):
    addresses = kubectl("get", "ipaddresspools.metallb.io", "-A", "-o", "jsonpath={.items[*].spec.addresses[*]}")
    assert cfg["aks"]["load_balancer"]["range"] in addresses


def test_tc04_arc_agents_running():
    pods = kubectl_json("get", "pods", "-n", "azure-arc")["items"]
    bad = [p["metadata"]["name"] for p in pods if p["status"]["phase"] not in ("Running", "Succeeded")]
    assert not bad, f"azure-arc pods not running: {bad}"
