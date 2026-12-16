"""TC-05..TC-12: data controller, SQL MI, replication, logins and CRUD permissions."""
import re
import uuid

import pytest

from helpers import kubectl, kubectl_json, sql


def test_tc05_data_controller_ready(cfg):
    state = kubectl("get", "datacontrollers", "-n", cfg["arc_data"]["namespace"],
                    "-o", "jsonpath={.items[0].status.state}")
    assert state == "Ready"


def test_tc06_sqlmi_ready(cfg):
    state = kubectl("get", "sqlmi", cfg["sqlmi"]["name"], "-n", cfg["arc_data"]["namespace"],
                    "-o", "jsonpath={.status.state}")
    assert state == "Ready"


def test_tc07_replicas_on_distinct_nodes(cfg):
    mi = cfg["sqlmi"]["name"]
    pods = [p for p in kubectl_json("get", "pods", "-n", cfg["arc_data"]["namespace"])["items"]
            if re.fullmatch(rf"{re.escape(mi)}-\d+", p["metadata"]["name"])]
    assert len(pods) == int(cfg["sqlmi"]["replicas"])
    nodes = {p["spec"]["nodeName"] for p in pods}
    assert len(nodes) == len(pods), f"replicas share nodes: {nodes}"


def test_tc08_database_synchronized(cfg, sql_primary, sql_admin_pw):
    db = cfg["sqlmi"]["database"]
    rows = sql(f"SELECT synchronization_state_desc FROM sys.dm_hadr_database_replica_states "
               f"WHERE DB_NAME(database_id)='{db}'", sql_primary, cfg["sqlmi"]["admin_login"], sql_admin_pw)
    assert len(rows) == int(cfg["sqlmi"]["replicas"])
    assert all(r == "SYNCHRONIZED" for r in rows), rows


def test_tc09_sample_data_loaded(cfg, sql_primary, sql_app_pw):
    rows = sql("SELECT COUNT(*) FROM SalesLT.Customer", sql_primary, "demoapp", sql_app_pw, cfg["sqlmi"]["database"])
    assert int(rows[0]) >= 847


def test_tc10_app_login_crud(cfg, sql_primary, sql_app_pw):
    """demoapp can Create, Read, Update and Delete a customer."""
    db, tag = cfg["sqlmi"]["database"], f"pytest-{uuid.uuid4().hex[:8]}"
    run = lambda q: sql(q, sql_primary, "demoapp", sql_app_pw, db)  # noqa: E731
    run(f"INSERT INTO SalesLT.Customer (FirstName, LastName, PasswordHash, PasswordSalt) VALUES ('Test','{tag}','x','x')")
    assert run(f"SELECT COUNT(*) FROM SalesLT.Customer WHERE LastName='{tag}'") == ["1"]
    run(f"UPDATE SalesLT.Customer SET CompanyName='Updated' WHERE LastName='{tag}'")
    assert run(f"SELECT CompanyName FROM SalesLT.Customer WHERE LastName='{tag}'") == ["Updated"]
    run(f"DELETE FROM SalesLT.Customer WHERE LastName='{tag}'")
    assert run(f"SELECT COUNT(*) FROM SalesLT.Customer WHERE LastName='{tag}'") == ["0"]


def test_tc11_reporting_login_is_read_only(cfg, sql_secondary, sql_pbi_pw):
    db = cfg["sqlmi"]["database"]
    rows = sql("SELECT COUNT(*) FROM SalesLT.Customer", sql_secondary, "pbireader", sql_pbi_pw, db)
    assert int(rows[0]) > 0
    with pytest.raises(RuntimeError):
        sql("DELETE FROM SalesLT.Customer WHERE 1=0", sql_secondary, "pbireader", sql_pbi_pw, db)


def test_tc12_secondary_is_read_only_replica(cfg, sql_secondary, sql_admin_pw):
    rows = sql("SELECT DATABASEPROPERTYEX(DB_NAME(), 'Updateability')", sql_secondary,
               cfg["sqlmi"]["admin_login"], sql_admin_pw, cfg["sqlmi"]["database"])
    assert rows == ["READ_ONLY"]
