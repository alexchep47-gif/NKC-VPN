#!/usr/bin/env python3
"""Test double of `xray api`, reproducing the behaviour of Xray-core v26.11.9.

It keeps what matters to NKC and what a permissive mock hides:
* an inbound snippet without `port` or `decryption` adds nobody, yet exits with 0;
* duplicates and unknown users are reported on stdout, still with exit code 0;
* a duplicate outbound tag or rule tag is a real failure (exit code 1).

State lives in the JSON file named by FAKE_XRAY_STATE; deleting it is a restart.
"""
import argparse
import json
import os
import sys
from pathlib import Path

STATE = Path(os.environ["FAKE_XRAY_STATE"])
INBOUND_TAG = "in-443-tcp"


def load():
    if STATE.exists():
        return json.loads(STATE.read_text())
    return {"users": {}, "outbounds": {}, "rules": {}, "stats": {}}


def fatal(message):
    print(message, file=sys.stderr)
    raise SystemExit(1)


def build_vless_inbound(inbound):
    """Same checks, in the same order, as InboundDetourConfig.Build + VLessInboundConfig.Build."""
    if not inbound.get("port"):
        return None, "Listen on AnyIP but no Port(s) set in InboundDetour."
    settings = inbound.get("settings", {})
    if settings.get("decryption") != "none":
        return None, 'VLESS settings: please add/set "decryption":"none" to every settings'
    return settings.get("clients", []), None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("group", choices=["api"])
    parser.add_argument("command")
    parser.add_argument("--server")
    parser.add_argument("--tag")
    parser.add_argument("--pattern")
    parser.add_argument("--append", action="store_true")
    parser.add_argument("args", nargs="*")
    options = parser.parse_args()
    state = load()
    command = options.command

    if command == "adu":
        added = 0
        for inbound in json.loads(Path(options.args[0]).read_text())["inbounds"]:
            print("processing inbound:", inbound["tag"])
            clients, error = build_vless_inbound(inbound)
            if error:
                print("failed to build config:", error)
                continue
            for client in clients:
                print("add user:", client["email"])
                if inbound["tag"] != INBOUND_TAG:
                    print("rpc error: code = Unknown desc = handler not found:", inbound["tag"])
                elif client["email"] in state["users"]:
                    print(f"rpc error: code = Unknown desc = User {client['email']} already exists.")
                else:
                    state["users"][client["email"]] = client
                    print("result: ok")
                    added += 1
        print("Added", added, "user(s) in total.")
    elif command == "rmu":
        removed = 0
        for email in options.args:
            print("remove user:", email)
            if options.tag != INBOUND_TAG:
                print("rpc error: code = Unknown desc = handler not found:", options.tag)
            elif state["users"].pop(email, None) is None:
                print(f"rpc error: code = Unknown desc = User {email} not found.")
            else:
                removed += 1
        print("Removed", removed, "user(s) in total.")
    elif command == "inbounduser":
        if options.tag != INBOUND_TAG:
            fatal(f"failed to get inbound user: handler not found: {options.tag}")
        users = [{"email": email, "account": {"id": user["id"]}} for email, user in state["users"].items()]
        print(json.dumps({"users": users} if users else {}))
    elif command == "ado":
        for outbound in json.loads(Path(options.args[0]).read_text())["outbounds"]:
            if outbound["tag"] in state["outbounds"]:
                fatal(f"failed to add outbound: existing tag found: {outbound['tag']}")
            state["outbounds"][outbound["tag"]] = outbound
        print("{}")
    elif command == "rmo":
        for tag in options.args:
            state["outbounds"].pop(tag, None)
        print("{}")
    elif command == "adrules":
        if not options.append:
            state["rules"] = {}
        for rule in json.loads(Path(options.args[0]).read_text())["routing"]["rules"]:
            if rule["ruleTag"] in state["rules"]:
                fatal(f"failed to perform AddRule: duplicate ruleTag {rule['ruleTag']}")
            state["rules"][rule["ruleTag"]] = rule
        print("{}")
    elif command == "rmrules":
        for tag in options.args:
            state["rules"].pop(tag, None)
        print("{}")
    elif command == "statsquery":
        print(json.dumps({"stat": [
            {"name": name, "value": value}
            for name, value in state["stats"].items() if options.pattern in name
        ]}))
    else:
        fatal(f"unknown command {command}")

    STATE.write_text(json.dumps(state))


if __name__ == "__main__":
    main()
