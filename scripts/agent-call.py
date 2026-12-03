#!/usr/bin/env python3
"""Sends one command to the in-app agent of an iOS simulator and prints its signed answer as JSON.

usage: agent-call.py <simulator udid> '<command as JSON>'

For the end-to-end tests: commands the CLI never sends on iOS (tapAt, which clients other than the CLI use) reach the
agent the CLI launched. Speaks gekko's protocol as the CLI does (protocol/Protocol.kt): the key is the user's token in
$GEKKO_HOME/token (default ~/.gekko/token), the agent's port the one the CLI gives the simulator. Exits 1 when the agent
answers an error, 2 when its answer is not signed for the request.
"""

import hashlib
import hmac
import http.client
import json
import os
import secrets
import sys

NONCE = "X-Gekko-Nonce"
SESSION = "X-Gekko-Session"
AUTH = "X-Gekko-Auth"


def agent_port(udid):
    """SimulatorPorts.agent: 20000 + 2 * (the Kotlin hash code of the UDID % 4000)."""
    code = 0
    for unit in udid.encode("utf-16-be").hex(" ", 2).split():
        code = (code * 31 + int(unit, 16)) & 0xFFFFFFFF
    return 20000 + 2 * ((code & 0x7FFFFFFF) % 4000)


def mac(key, message):
    return hmac.new(key, message, hashlib.sha256).hexdigest()


def post(port, key, session, command):
    """One signed request; returns the answer's status, session and JSON once its signature is checked."""
    body = json.dumps(command).encode()
    nonce = secrets.token_hex(16)
    endpoint = str(port)
    request = f"gekko-req\n{endpoint}\n{session}\n{nonce}\n".encode() + body
    connection = http.client.HTTPConnection("127.0.0.1", port, timeout=60)
    try:
        connection.request("POST", "/", body, {
            "Content-Type": "application/json", "Connection": "close",
            NONCE: nonce, SESSION: session, AUTH: mac(key, request),
        })
        response = connection.getresponse()
        raw = response.read()
    finally:
        connection.close()
    answered = response.getheader(SESSION)
    given = response.getheader(AUTH)
    expected = None if answered is None else mac(
        key, f"gekko-res\n{endpoint}\n{answered}\n{nonce}\n{response.status}\n".encode() + raw)
    if given is None or not hmac.compare_digest(expected or "", given):
        print(f"the answer on port {port} is not signed for the request: HTTP {response.status} {raw[:200]!r}",
              file=sys.stderr)
        sys.exit(2)
    return response.status, answered, json.loads(raw)


def main():
    udid, command = sys.argv[1], json.loads(sys.argv[2])
    home = os.environ.get("GEKKO_HOME") or os.path.join(os.path.expanduser("~"), ".gekko")
    with open(os.path.join(home, "token")) as file:
        key = file.read().strip().encode()
    port = agent_port(udid)
    _, session, _ = post(port, key, "", {"type": "hello"})
    _, _, answer = post(port, key, session, command)
    print(json.dumps(answer))
    sys.exit(1 if answer.get("type") == "error" else 0)


main()
