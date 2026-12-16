"""Flatten config/env.yaml into CFG_* environment variables.

Usage (pipeline):  python scripts/load_config.py >> $env:GITHUB_ENV
Usage (local):     python scripts/load_config.py --ps | Invoke-Expression
"""
import pathlib
import sys

import yaml

ROOT = pathlib.Path(__file__).resolve().parents[1]


def flatten(prefix, value, out):
    if isinstance(value, dict):
        for k, v in value.items():
            flatten(f"{prefix}_{k}".upper(), v, out)
    elif isinstance(value, list):
        out[prefix] = ",".join(str(x) for x in value)
    else:
        out[prefix] = "" if value is None else str(value)


def main():
    cfg = yaml.safe_load((ROOT / "config" / "env.yaml").read_text(encoding="utf-8"))
    out = {}
    flatten("CFG", cfg, out)
    suffix = cfg["naming"]["suffix"]
    out["CFG_KV_NAME"] = f"kv-aksdemo-{suffix}"
    out["CFG_ACR_NAME"] = f"acraksdemo{suffix.replace('-', '')}"
    out["CFG_REPO_ROOT"] = str(ROOT)

    if "--ps" in sys.argv:
        for k, v in out.items():
            print(f"$env:{k} = '{v}'")
    else:
        for k, v in out.items():
            print(f"{k}={v}")


if __name__ == "__main__":
    main()
