#!/usr/bin/env bash
set -euo pipefail
image=${1:?Pass the locally built runtime image}
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
labels=()
if [[ $(dirname "$root") == "$HOME/.t3/worktrees/inbox-walk" ]]; then
  labels=(--label "io.bytefleet.worktree=$root" --label io.bytefleet.lifecycle=disposable)
fi
container=$(docker run --detach --rm "${labels[@]}" -e MAIL_REVIEW_DEMO=1 "$image")
trap 'docker stop "$container" >/dev/null' EXIT
for attempt in $(seq 1 30); do
  if docker exec "$container" node -e "fetch('http://127.0.0.1:3000/readyz').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"; then break; fi
  sleep 1
done
docker exec "$container" node --input-type=module -e '
import assert from "node:assert/strict";
import { access, constants, readdir } from "node:fs/promises";
assert.equal(process.versions.node.split(".")[0], "24");
assert.notEqual(process.getuid(), 0);
await access("/data", constants.W_OK);
assert.ok(!(await readdir("/app/dist", { recursive: true })).some(path => path.endsWith(".map")), "Public source maps must be absent");
const base = "http://127.0.0.1:3000";
for (const path of ["/healthz", "/readyz", "/"]) assert.equal((await fetch(base + path)).status, 200);
for (let attempt = 0; attempt < 50; attempt += 1) {
  const todo = await (await fetch(base + "/api/todo")).json();
  assert.equal(todo.mode, "demo");
  if (todo.buckets.length > 0 && todo.buckets.every((bucket) => !bucket.unsorted)) break;
  assert.ok(attempt < 49, "Demo triage must sort the sample mail");
  await new Promise(resolve => setTimeout(resolve, 100));
}
console.log("Node 24 non-root demo runtime, static assets and SQLite triage passed.");
'
