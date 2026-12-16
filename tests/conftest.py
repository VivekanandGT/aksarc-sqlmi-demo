import pathlib

import pytest
import requests
import urllib3

from helpers import CFG, WORK, ensure_kubeconfig, kv_secret, svc_ip



@pytest.fixture(scope="session")
def cfg():
    return CFG


@pytest.fixture(scope="session", autouse=True)
def kubeconfig():
    return ensure_kubeconfig()


@pytest.fixture(scope="session")
def sql_admin_pw():
    return kv_secret("sql-admin-password")


@pytest.fixture(scope="session")
def sql_app_pw():
    return kv_secret("sql-app-password")


@pytest.fixture(scope="session")
def sql_pbi_pw():
    return kv_secret("sql-pbi-password")


@pytest.fixture(scope="session")
def api_key():
    return kv_secret("api-key")


@pytest.fixture(scope="session")
def sql_primary(cfg):
    return f"{svc_ip(cfg['sqlmi']['name'] + '-external-svc', cfg['arc_data']['namespace'])},1433"


@pytest.fixture(scope="session")
def sql_secondary(cfg):
    return f"{svc_ip(cfg['sqlmi']['name'] + '-secondary-external-svc', cfg['arc_data']['namespace'])},1433"


@pytest.fixture(scope="session")
def ca_bundle():
    """The app's self-signed certificate, so HTTPS is verified like a real client would."""
    path = pathlib.Path(WORK) / "app-tls.crt"
    path.write_text(kv_secret("app-tls-crt"))
    return str(path)


@pytest.fixture(scope="session")
def base_url(cfg):
    return f"https://{cfg['app']['hostname']}"


@pytest.fixture(scope="session")
def http(ca_bundle):
    urllib3.disable_warnings()
    s = requests.Session()
    s.verify = ca_bundle
    return s
