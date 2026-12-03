"""Collect the bug reports and suggestions sent from inside the app.

  python tools/fetch_reports.py            save new ones to reports/ and file them as issues
  python tools/fetch_reports.py --no-file  only save them

Each report waiting in the relay's inbox is saved as reports/<id>.json, filed as an issue in the
PRIVATE reports repo RexTheLost/lyrian-tablet-reports (labels bug / suggestion, from-app) and marked filed. Test reports are only saved.
The relay admin key is ANGELS_TABLE_ADMIN_KEY in D:/AI/.env (never printed).
"""
import json, subprocess, sys, time, urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RELAY = "https://angels-table-relay.pinball-leaderboard.workers.dev"
REPO = "RexTheLost/lyrian-tablet-reports"   # PRIVATE: reports can hold personal details (source repo is public)
UA = {"User-Agent": "lyrian-tablet-tools"}


def admin_key() -> str:
    for line in open(r"D:\AI\.env", encoding="utf8"):
        if line.startswith("ANGELS_TABLE_ADMIN_KEY="):
            return line.split("=", 1)[1].strip()
    sys.exit("ANGELS_TABLE_ADMIN_KEY is missing from D:/AI/.env")


def call(method: str, path: str, body=None) -> dict:
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(RELAY + path, data=data, method=method, headers={**UA, "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.loads(r.read() or b"{}")


def main() -> None:
    key = admin_key()
    reports = call("GET", f"/reports?key={key}").get("reports", [])
    out = ROOT / "reports"
    out.mkdir(exist_ok=True)
    if not reports:
        print("No new reports.")
        return
    for lbl, color in [("bug", "d73a4a"), ("suggestion", "a2eeef"), ("from-app", "ededed")]:
        subprocess.run(["gh", "label", "create", lbl, "--repo", REPO, "--color", color, "--force"], capture_output=True)
    for r in reports:
        info = json.loads(r.get("info") or "{}")
        (out / f"{r['id']}.json").write_text(json.dumps({**r, "info": info}, indent=2), encoding="utf8")
        when = time.strftime("%Y-%m-%d %H:%M", time.gmtime(r["at"] / 1000))
        print(f"#{r['id']} {r['kind']} {when}: {r['text'][:100]}")
        if r.get("test") or "--no-file" in sys.argv:
            if r.get("test"):
                call("POST", f"/reports/{r['id']}/filed?key={key}", {"url": "test"})
            continue
        title = ("Suggestion: " if r["kind"] == "suggestion" else "Bug: ") + r["text"].split("\n")[0][:70]
        details = "\n".join(f"- **{k}:** {v}" for k, v in info.items())
        body = f"{r['text']}\n\n---\nSent from inside the app (report #{r['id']}, {when} UTC).\n\n{details}"
        res = subprocess.run(["gh", "issue", "create", "--repo", REPO, "--title", title, "--body", body,
                              "--label", r["kind"], "--label", "from-app"], capture_output=True, text=True)
        url = res.stdout.strip()
        if res.returncode == 0 and url:
            call("POST", f"/reports/{r['id']}/filed?key={key}", {"url": url})
            print("   filed:", url)
        else:
            print("   not filed:", res.stderr.strip()[:200])


if __name__ == "__main__":
    main()
