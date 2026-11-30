# The stub hc's body; bin/hc runs it. See bin/hc for the contract.
import json, os, sys, time

d = os.environ["HC_STUB_DIR"]
args = sys.argv[1:]
fail = os.environ.get("HC_STUB_FAIL", "")
fail_method = os.environ.get("HC_STUB_FAIL_METHOD", "")

def append(name, obj):
    with open(os.path.join(d, name), "a") as f:
        f.write(json.dumps(obj) + "\n")

def canned(name):
    p = os.path.join(d, "replies", name + ".json")
    if os.path.exists(p):
        with open(p) as f:
            return json.load(f)
    return None

def counter():
    p = os.path.join(d, "counter")
    n = int(open(p).read()) + 1 if os.path.exists(p) else 1
    open(p, "w").write(str(n))
    return n

def block():
    sys.stdout.flush()
    while True:
        time.sleep(3600)

append("calls.jsonl", {"argv": args})

def failing(method):
    return fail and (not fail_method or fail_method == method)

def down():
    sys.stderr.write(json.dumps({"error": {"message": "core not running", "hint": "hc server start"}}) + "\n")
    sys.exit(1)

def default(method, p):
    t = p.get("terminal")
    if method == "terminal.run":
        n = counter()
        return {"address": "t%d" % n, "argv": p.get("argv") or [], "cwd": p.get("cwd"),
                "labels": p.get("labels") or {}, "state": "live", "created_ms": n}
    if method == "server.status":
        return {"version": "0.1.22", "pid": 4242, "live": 0, "finished": 0}
    if method == "terminal.kill":
        return {"address": t, "state": "finished", "reason": "killed"}
    if method == "terminal.rm":
        return {"removed": t}
    if method == "terminal.label":
        return {"address": t, "labels": p.get("labels") or {}, "state": "live"}
    if method == "terminal.list":
        return {"terminals": [], "hidden_finished": 0, "machines": []}
    if method == "terminal.get":
        return {"address": t, "state": "live", "labels": {}}
    return {}

cmd = args[0] if args else ""

if cmd == "connect":
    line = sys.stdin.readline()
    req = json.loads(line)
    append("rpc.jsonl", req)
    method = req.get("method", "")
    if failing(method):
        if fail == "down":
            down()
        if fail == "timeout":
            time.sleep(120)
        if fail.startswith("refused:"):
            kind = fail.split(":", 1)[1]
            print(json.dumps({"jsonrpc": "2.0", "id": req.get("id"),
                              "error": {"code": -32000, "message": "refused: " + kind, "data": {"kind": kind}}}))
            sys.exit(0)
    res = canned(method)
    if res is None:
        res = default(method, req.get("params") or {})
    print(json.dumps({"jsonrpc": "2.0", "id": req.get("id"), "result": res}))
    sys.exit(0)

if fail == "down" and not fail_method:
    down()
if fail == "timeout" and not fail_method:
    time.sleep(120)

if cmd == "attach":
    print("stub-attach " + (args[-1] if len(args) > 1 else "?"))
    block()

if cmd == "events":
    snap = os.path.join(d, "snapshot.json")
    print(open(snap).read().strip() if os.path.exists(snap) else json.dumps({"terminals": []}))
    block()

words = [a for a in args if a != "--json"]
res = canned(cmd)
if res is None:
    if cmd == "get" and len(words) > 1:
        res = {"address": words[1], "state": "live", "labels": {}}
    elif cmd == "ls":
        res = {"terminals": [], "hidden_finished": 0, "machines": []}
    else:
        res = {}
print(json.dumps(res))
