#!/usr/bin/env bash
# Copies a week's finished videos and their captions to the Desktop, one folder
# per day:  ~/Desktop/Promesas week of 2026-12-21/2026-12-21 Monday/
#             1 - 05.30 Gospel Luke 1.39-45 (the Visitation).mp4
#             1 - 05.30 Gospel Luke 1.39-45 (the Visitation).txt   <- caption
# Safe to run again as more videos finish: it overwrites what is there.
#   content_plans/export_week.sh content_plans/2026-12-21_promesas_week.yml
set -euo pipefail
plan="${1:?usage: export_week.sh PLAN.yml}"
container="${CONTAINER:-content-studio-app-1}"

json="$(docker exec "$container" sh -lc "cd /apps/content_creation_system && bin/rails runner content_plans/export_week.rb '$plan'" \
  | sed -n 's/^EXPORT_JSON=//p')"
[ -n "$json" ] || { echo "export_week.rb printed nothing" >&2; exit 1; }

EXPORT_JSON="$json" python3 - <<'PY'
import datetime, json, os, re, shutil

rows = json.loads(os.environ["EXPORT_JSON"])
first = min(r["date"] for r in rows)
root = os.path.expanduser(f"~/Desktop/Promesas week of {first}")
for date in sorted({r["date"] for r in rows}):
    day = [r for r in rows if r["date"] == date]
    day.sort(key=lambda r: r["time"])
    name = datetime.date.fromisoformat(date).strftime("%Y-%m-%d %A")
    folder = os.path.join(root, name)
    os.makedirs(folder, exist_ok=True)
    for i, r in enumerate(day, 1):
        label = re.sub(r'[\\/:*?"<>|]', ".", r["label"]).replace("..", ".")
        base = os.path.join(folder, f"{i} - {r['time'].replace(':', '.')} {label}")
        if r["status"] != "ready":
            print(f"not ready ({r['status']}, story {r['story_id']}): {date} {r['time']} {r['label']}")
            continue
        shutil.copyfile(r["video"], base + ".mp4")
        with open(base + ".txt", "w") as f:
            f.write(r["caption"].strip() + "\n")
        print(f"exported: {date} {r['time']} {r['label']}")
print(f"\nFolder: {root}")
PY
