"""Small wrappers around kubectl, az and sqlcmd so tests read like the runbook."""
import json
import os
import pathlib
import subprocess
import tempfile
import time

import yaml

ROOT = pathlib.Path(__file__).resolve().parents[1]
CFG = yaml.safe_load((ROOT / "config" / "env.yaml").read_text(encoding="utf-8"))
KV = f"kv-aksdemo-{CFG['naming']['suffix']}"
WORK = pathlib.Path(tempfile.gettempdir()) / "aksarc-demo"
WORK.mkdir(exist_ok=True)


def run(cmd, check=True, timeout=300, env=None):
    """Run a command list; return stdout (str). Raises on non-zero exit when check=True."""
    res = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout,
                         env={**os.environ, **(env or {})}, shell=False)
    if check and res.returncode != 0:
        raise RuntimeError(f"{' '.join(cmd[:4])}... failed ({res.returncode}): {res.stderr.strip()[:500]}")
    return res.stdout.strip()


def az(*args, check=True):
    exe = "az.cmd" if os.name == "nt" else "az"
    return run([exe, *args], check=check)


def kv_secret(name):
    return az("keyvault", "secret", "show", "--vault-name", KV, "-n", name, "--query", "value", "-o", "tsv")


def kubectl(*args, check=True, timeout=300):
    return run(["kubectl", *args], check=check, timeout=timeout)


def kubectl_json(*args):
    return json.loads(kubectl(*args, "-o", "json"))


def ensure_kubeconfig():
    path = WORK / "kubeconfig"
    if path.exists():
        path.unlink()
    az("aksarc", "get-credentials", "-g", CFG["naming"]["resource_group"], "-n", CFG["aks"]["name"],
       "--admin", "--file", str(path))
    os.environ["KUBECONFIG"] = str(path)
    return path


def svc_ip(name, namespace):
    return kubectl("get", "svc", name, "-n", namespace, "-o", "jsonpath={.status.loadBalancer.ingress[0].ip}")


def sql(query, endpoint, user, password, database="master", check=True, timeout=60):
    """Run a query with sqlcmd; returns list of output lines (no headers)."""
    out = run(["sqlcmd", "-S", endpoint, "-U", user, "-C", "-d", database, "-h", "-1", "-W",
               "-b", "-l", "15", "-Q", f"SET NOCOUNT ON; {query}"],
              check=check, timeout=timeout, env={"SQLCMDPASSWORD": password})
    return [line for line in out.splitlines() if line.strip()]


def wait_until(fn, timeout_s, interval_s=5, what="condition"):
    deadline = time.time() + timeout_s
    last = None
    while time.time() < deadline:
        try:
            last = fn()
            if last:
                return last
        except Exception as exc:  # noqa: BLE001 - keep polling through transient errors
            last = exc
        time.sleep(interval_s)
    raise AssertionError(f"Timed out waiting for {what} (last: {last})")
