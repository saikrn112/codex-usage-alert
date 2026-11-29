#!/usr/bin/env python3
import argparse
import datetime
import fcntl
import json
import os
from pathlib import Path
import plistlib
import queue
import shutil
import subprocess
import sys
import threading
import time
import urllib.parse
import urllib.request

ROOT = Path.home() / ".config/codex-alert"
STATE = ROOT / "state.json"
CONFIG = ROOT / "config.json"
LABEL = "com.codex.usage-alert"
PLIST = Path.home() / "Library/LaunchAgents" / (LABEL + ".plist")

def read_limits(binary):
    p = subprocess.Popen([binary, "app-server"], stdin=subprocess.PIPE,
                         stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                         text=True, bufsize=1)
    lines = queue.Queue()
    def reader():
        for line in p.stdout:
            lines.put(line)
        lines.put(None)
    threading.Thread(target=reader, daemon=True).start()
    def send(message):
        p.stdin.write(json.dumps(message) + "\n")
        p.stdin.flush()
    def receive(identifier):
        deadline = time.monotonic() + 30
        while True:
            line = lines.get(timeout=max(0, deadline-time.monotonic()))
            if line is None:
                raise RuntimeError("Codex server closed")
            msg = json.loads(line)
            if msg.get("id") == identifier:
                if "error" in msg:
                    raise RuntimeError("Codex request failed")
                return msg["result"]
    try:
        send({"id":1,"method":"initialize","params":{"clientInfo":{"name":"codex-alert","version":"0.1.0"}}})
        receive(1)
        send({"method":"initialized"})
        send({"id":2,"method":"account/rateLimits/read","params":{}})
        return receive(2)
    finally:
        p.kill()
        p.wait()
        p.stdin.close()
        p.stdout.close()

def classify(data):
    allowed = data.get("ordinaryUsageAllowed")
    account = data.get("accountId")
    if not isinstance(account, str) or not account:
        return None
    if type(allowed) is not bool:
        return None
    return {"account": account, "available": allowed}

def transition(previous, current):
    return bool(previous and current and previous["account"] == current["account"]
                and previous["available"] is False and current["available"] is True)

def save_state(value):
    tmp = STATE.with_suffix(".tmp")
    tmp.write_text(json.dumps(value))
    tmp.chmod(0o600)
    tmp.replace(STATE)

def notify(config, message):
    body = urllib.parse.urlencode({"token":config["app_token"],"user":config["user_key"],
        "title":"Codex Usage Alert","message":message,
        "url":"https://chatgpt.com/codex/settings/usage"}).encode()
    with urllib.request.urlopen("https://api.pushover.net/1/messages.json", body, timeout=20) as r:
        if json.load(r).get("status") != 1:
            raise RuntimeError("Pushover rejected notification")

def load_config():
    return json.loads(CONFIG.read_text())

def watch(config):
    with (ROOT / "watch.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        previous = json.loads(STATE.read_text()) if STATE.exists() else None
        delay = max(30, int(config.get("interval",60)))
        backoff = delay
        while True:
            try:
                current = classify(read_limits(config["codex"]))
                if current is not None:
                    if transition(previous, current):
                        notify(config, "Codex included usage is available again.")
                    if current != previous:
                        save_state(current)
                        previous = current
                else:
                    print("Availability unknown; no alert sent", flush=True)
                backoff = delay
            except Exception as exc:
                print(datetime.datetime.now().isoformat(), type(exc).__name__, flush=True)
                backoff = min(900, backoff * 2)
            time.sleep(backoff)

def install():
    PLIST.parent.mkdir(parents=True, exist_ok=True)
    domain = "gui/" + str(os.getuid())
    subprocess.run(["launchctl","bootout",domain+"/"+LABEL],capture_output=True)
    with PLIST.open("wb") as f:
        plistlib.dump({"Label":LABEL,"ProgramArguments":[sys.executable,
            str(Path(__file__).resolve()),"watch"],"RunAtLoad":True,"KeepAlive":True,
            "StandardOutPath":str(ROOT/"monitor.log"),
            "StandardErrorPath":str(ROOT/"monitor.log")},f)
    subprocess.run(["launchctl","bootstrap",domain,str(PLIST)],check=True)

def main():
    os.umask(0o077)
    ROOT.mkdir(parents=True, exist_ok=True)
    parser = argparse.ArgumentParser()
    parser.add_argument("command",choices=["setup","status","watch","test","install","uninstall"])
    cmd = parser.parse_args().command
    if cmd == "setup":
        import getpass
        binary = input("Absolute Codex executable path ["+str(shutil.which("codex") or "")+"]: ").strip() or shutil.which("codex")
        if not binary or not Path(binary).is_file():
            parser.error("Codex executable required")
        CONFIG.write_text(json.dumps({"codex":str(Path(binary).resolve()),"interval":60,
            "app_token":getpass.getpass("Pushover application token: "),
            "user_key":getpass.getpass("Pushover user key: ")}))
        CONFIG.chmod(0o600)
    elif cmd == "uninstall":
        subprocess.run(["launchctl","bootout","gui/"+str(os.getuid())+"/"+LABEL],capture_output=True)
        PLIST.unlink(missing_ok=True)
    else:
        config = load_config()
        if cmd == "watch":
            watch(config)
        elif cmd == "test":
            notify(config,"Test notification from Codex Usage Alert")
        elif cmd == "install":
            install()
        elif cmd == "status":
            data = read_limits(config["codex"])
            print("Ordinary usage allowed:",data.get("ordinaryUsageAllowed"))
            for name in ("primary","secondary"):
                window = data.get("rateLimits",{}).get(name)
                if window:
                    reset = window.get("resetsAt")
                    print(name, "remaining:",100-window["usedPercent"],"%",
                          "reset:",datetime.datetime.fromtimestamp(reset).astimezone().isoformat() if reset else "unknown")

if __name__ == "__main__":
    main()
