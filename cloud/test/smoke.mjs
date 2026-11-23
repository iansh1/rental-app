// Smoke test against a running `wrangler dev`. Usage: node test/smoke.mjs [base] [--expiry]
// --expiry expects the server to be started with `--var SESSION_SECONDS:3`.
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

const base = process.argv[2]?.startsWith("http") ? process.argv[2] : "http://localhost:8787";
const key = readFileSync(new URL("../.dev.vars", import.meta.url), "utf8").match(/^DEVICE_KEY=(.+)$/m)[1];
const auth = { Authorization: `Bearer ${key}` };
const jpeg = new Uint8Array(2048); jpeg.set([0xff, 0xd8, 0xff, 0xe0]);
const put = (id, body, type = "image/jpeg") => fetch(`${base}/u/${id}/photo`, { method: "PUT", headers: { "Content-Type": type }, body });
const create = async () => { const r = await fetch(`${base}/api/sessions`, { method: "POST", headers: auth }); assert.equal(r.status, 201); return r.json(); };
const status = (id, headers = auth) => fetch(`${base}/api/sessions/${id}`, { headers });

if (process.argv.includes("--expiry")) {
  const s = await create();
  assert.equal((await put(s.id, jpeg)).status, 200);
  await new Promise((r) => setTimeout(r, 5000));
  assert.equal((await status(s.id)).status, 404, "expired link is gone");
  assert.equal((await fetch(`${base}/api/sessions/${s.id}/photo`, { headers: auth })).status, 404, "expired photo is gone");
  assert.equal((await put(s.id, jpeg)).status, 404, "expired link takes no uploads");
  assert.match(await (await fetch(`${base}/u/${s.id}`)).text(), /expired/);
  console.log("expiry ok");
  process.exit(0);
}

assert.equal((await fetch(`${base}/api/sessions`, { method: "POST" })).status, 401);
assert.equal((await fetch(`${base}/api/sessions`, { method: "POST", headers: { Authorization: "Bearer wrong" } })).status, 401);
const s = await create();
assert.match(s.id, /^[A-Za-z0-9_-]{22}$/);
assert.equal(s.url, `${base}/u/${s.id}`);
assert.equal((await status(s.id, {})).status, 401);
assert.deepEqual(await (await status(s.id)).json(), { status: "waiting" });
assert.equal((await fetch(`${base}/api/sessions/${s.id}/photo`, { headers: auth })).status, 404, "no photo yet");

const page = await fetch(s.url);
assert.equal(page.status, 200);
assert.match(await page.text(), /Choose a photo/);
assert.match(page.headers.get("content-security-policy"), /default-src 'none'/);
assert.match(await (await fetch(`${base}/u/${"A".repeat(22)}`)).text(), /expired/);
assert.match(await (await fetch(`${base}/privacy`)).text(), /How your photo is handled/);

assert.equal((await put(s.id, jpeg, "image/png")).status, 415);
assert.equal((await put(s.id, new TextEncoder().encode("not a jpeg"))).status, 415);
assert.equal((await put(s.id, new Uint8Array(8 * 1024 * 1024 + 1))).status, 413);
assert.equal((await put("A".repeat(22), jpeg)).status, 404);
assert.equal((await put(s.id, jpeg)).status, 200);
assert.deepEqual(await (await status(s.id)).json(), { status: "ready" });
assert.equal((await fetch(`${base}/api/sessions/${s.id}/photo`)).status, 401);
const photo = await fetch(`${base}/api/sessions/${s.id}/photo`, { headers: auth });
assert.equal(photo.headers.get("content-type"), "image/jpeg");
assert.deepEqual(new Uint8Array(await photo.arrayBuffer()), jpeg);

assert.equal((await fetch(`${base}/api/sessions/${s.id}`, { method: "DELETE", headers: auth })).status, 204);
assert.equal((await status(s.id)).status, 404);
assert.equal((await fetch(`${base}/api/sessions/${s.id}/photo`, { headers: auth })).status, 404);
assert.equal((await put(s.id, jpeg)).status, 404);

const capped = await create();
for (let i = 0; i < 5; i++) assert.equal((await put(capped.id, jpeg)).status, 200);
assert.equal((await put(capped.id, jpeg)).status, 429, "sixth upload is refused");
await fetch(`${base}/api/sessions/${capped.id}`, { method: "DELETE", headers: auth });
console.log("smoke ok");
