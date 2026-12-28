"""Temporary: made-up logs for the pictures of the design branch."""
import datetime as dt, json, os, random, sys, time
random.seed(4)
home = sys.argv[1]
now = dt.datetime.now(dt.timezone.utc)
iso = lambda d: d.strftime("%Y-%m-%dT%H:%M:%S.000Z")
def write(path, lines):
    p = os.path.join(home, path); os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w") as f: f.write("\n".join(json.dumps(x) for x in lines) + "\n")
P = ["ember", "site-perso", "bot-discord", "api-meteo", "notes", "portfolio", "scripts"]
HOURS = [8, 9, 9, 10, 10, 11, 14, 15, 15, 15, 16, 17, 21, 22]
def when(day):
    h = random.choice(HOURS)
    return (now - dt.timedelta(days=day)).replace(hour=h, minute=random.randrange(60), second=0)
n = 0
for day in range(0, 75):
    for s in range(random.choice([0, 1, 2, 2, 3, 4]) if day else 2):
        t = when(day) if day else now - dt.timedelta(minutes=50 + 90 * s)
        proj = random.choices(P, [9, 5, 3, 2, 2, 1, 1])[0]; model = random.choices(["claude-opus-4-5", "claude-sonnet-4-5", "claude-haiku-4-5"], [3, 5, 2])[0]
        sid = f"c{day}-{s}"; ls = [{"type": "summary", "summary": random.choice(["Refaire la page d'accueil", "Corriger le graphique des quotas", "Ajouter l'export CSV", "Écrire les tests du parseur"]), "leafUuid": sid}]
        for i in range(random.randrange(6, 40)):
            n += 1; t += dt.timedelta(seconds=random.randrange(20, 200))
            if t > now: break
            ls.append({"type": "assistant", "timestamp": iso(t), "cwd": f"/Users/demo/{proj}", "sessionId": sid, "requestId": f"r{n}", "message": {"id": f"m{n}", "model": model,
                "content": [{"type": "tool_use", "id": f"t{n}", "name": random.choice(["Bash", "Read", "Edit", "Grep"]), "input": {}}],
                "usage": {"input_tokens": random.randrange(500, 9000), "output_tokens": random.randrange(300, 5000), "cache_read_input_tokens": random.randrange(20000, 160000), "cache_creation_input_tokens": random.randrange(1000, 12000)}}})
        write(f".claude/projects/-Users-demo-{proj}/{sid}.jsonl", ls)
    if day % 2 == 0 or day < 8:
        t = when(day) if day else now - dt.timedelta(minutes=70); proj = random.choices(P, [3, 5, 4, 2, 1, 1, 1])[0]
        ls = [{"timestamp": iso(t), "type": "session_meta", "payload": {"id": f"x{day}", "cwd": f"/Users/demo/{proj}"}}, {"timestamp": iso(t), "type": "turn_context", "payload": {"model": "gpt-5-codex"}}]
        tot = dict(input_tokens=0, cached_input_tokens=0, output_tokens=0)
        for i in range(random.randrange(8, 30)):
            t += dt.timedelta(seconds=random.randrange(30, 160)); last = dict(input_tokens=random.randrange(30000, 90000), cached_input_tokens=random.randrange(9000, 29000), output_tokens=random.randrange(900, 6000))
            if t > now: break
            for k in tot: tot[k] += last[k]
            ls.append({"timestamp": iso(t), "type": "event_msg", "payload": {"type": "token_count", "info": {"total_token_usage": dict(tot), "last_token_usage": last}, "rate_limits": {
                "primary": {"used_percent": 9 + i * 0.5, "window_minutes": 300, "resets_at": time.time() + 3.1 * 3600}, "secondary": {"used_percent": 22.0, "window_minutes": 10080, "resets_at": time.time() + 4.2 * 86400}}}})
        d = (now - dt.timedelta(days=day)).strftime("%Y/%m/%d")
        write(f".codex/sessions/{d}/rollout-x{day}.jsonl", ls)
    if day % 3 == 0:
        t = when(day) if day else now - dt.timedelta(minutes=30); ms = []
        for i in range(random.randrange(5, 20)):
            t += dt.timedelta(seconds=90)
            if t > now: break
            ms.append({"id": f"g{day}-{i}", "timestamp": iso(t), "type": "gemini", "model": "gemini-2.5-pro", "tokens": {"input": random.randrange(9000, 90000), "output": random.randrange(500, 5000), "cached": 4000, "thoughts": 300, "tool": 0, "total": 0}})
        p = os.path.join(home, f".gemini/tmp/demo/chats/session-{day}.json"); os.makedirs(os.path.dirname(p), exist_ok=True)
        json.dump({"sessionId": f"g{day}", "messages": ms}, open(p, "w"))
# Quotas of Claude: a week eaten too fast, a session that holds, a calm Opus.
q = []; T = time.time()
def curve(label, minutes, left, end, bumps):
    reset = T + left; start = reset - minutes * 60
    for i in range(121):
        f = i / 120; used = end * (sum(max(0, min(1, (f - a) / (b - a))) * w for a, b, w in bumps) / sum(w for *_, w in bumps))
        q.append(dict(provider="claude", label=label, t=start + (T - start) * f, used=round(used, 1), resets=reset, src="live"))
curve("7 j", 10080, 3.6 * 86400, 60, [(0, .25, 2), (.35, .55, 3), (.7, 1, 5)])
curve("5 h", 300, 2.2 * 3600, 34, [(0, .5, 2), (.6, 1, 2)])
curve("7 j Opus", 10080, 3.6 * 86400, 18, [(0, 1, 1)])
p = os.path.join(home, "Library/Application Support/Ember/quota-history.json"); os.makedirs(os.path.dirname(p), exist_ok=True)
json.dump(q, open(p, "w"))
