import { DurableObject } from "cloudflare:workers";
import { privacyPage, uploadPage } from "./pages";

const SESSION_SECONDS = 10 * 60; // upload links live for 10 minutes
const MAX_BYTES = 8 * 1024 * 1024; // the page shrinks photos to well under this
const MAX_ATTEMPTS = 5; // uploads per link, so a guest can swap a wrong photo
const ID = /^[A-Za-z0-9_-]{22}$/;
const photoKey = (id: string) => `photos/${id}.jpg`;

type State = "waiting" | "ready";

/** One upload link. Holds its state, and deletes itself and its photo when the link expires. */
export class UploadSession extends DurableObject<Env> {
  async create(id: string, expiresAt: number): Promise<void> {
    await this.ctx.storage.put({ id, expiresAt, state: "waiting" satisfies State, attempts: 0 });
    await this.ctx.storage.setAlarm(expiresAt);
  }

  private async live(): Promise<Map<string, unknown> | null> {
    const s = await this.ctx.storage.get(["id", "expiresAt", "state", "attempts"]);
    return s.has("id") && (s.get("expiresAt") as number) > Date.now() ? s : null;
  }

  async status(): Promise<State | null> {
    return ((await this.live())?.get("state") as State | undefined) ?? null;
  }

  /** Reserves one upload attempt. */
  async beginUpload(): Promise<"ok" | "gone" | "too-many"> {
    const s = await this.live();
    if (!s) return "gone";
    const attempts = s.get("attempts") as number;
    if (attempts >= MAX_ATTEMPTS) return "too-many";
    await this.ctx.storage.put("attempts", attempts + 1);
    return "ok";
  }

  /** Stores the photo, unless the link ended while it was uploading. */
  async savePhoto(bytes: ArrayBuffer): Promise<boolean> {
    const s = await this.live();
    if (!s) return false;
    await this.env.PHOTOS.put(photoKey(s.get("id") as string), bytes, { httpMetadata: { contentType: "image/jpeg" } });
    await this.ctx.storage.put("state", "ready" satisfies State);
    return true;
  }

  async destroy(): Promise<void> {
    const id = await this.ctx.storage.get<string>("id");
    if (id) await this.env.PHOTOS.delete(photoKey(id));
    await this.ctx.storage.deleteAlarm();
    await this.ctx.storage.deleteAll();
  }

  async alarm(): Promise<void> {
    await this.destroy();
  }
}

/**
 * Content check before a photo is stored. Not connected yet: every photo passes.
 * When a moderation service is added, return false for rejected photos and
 * throw on service errors (the upload route rejects the photo in both cases).
 */
async function moderate(_bytes: ArrayBuffer, _env: Env): Promise<boolean> {
  return true;
}

const headers = {
  "Cache-Control": "no-store",
  "Referrer-Policy": "no-referrer",
  "X-Content-Type-Options": "nosniff",
  "X-Robots-Tag": "noindex",
};
const json = (body: unknown, status = 200) => Response.json(body, { status, headers });
const html = (body: string, status = 200) =>
  new Response(body, {
    status,
    headers: {
      ...headers,
      "Content-Type": "text/html; charset=utf-8",
      "Content-Security-Policy":
        "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; img-src blob:; form-action 'none'; frame-ancestors 'none'; base-uri 'none'",
    },
  });

async function digest(text: string): Promise<ArrayBuffer> {
  return crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
}

/** True when the request carries this property's device key. */
async function fromDevice(request: Request, env: Env): Promise<boolean> {
  const sent = request.headers.get("Authorization")?.match(/^Bearer (.+)$/)?.[1];
  if (!sent || !env.DEVICE_KEY) return false;
  // Compare digests so the comparison takes the same time whatever was sent.
  return crypto.subtle.timingSafeEqual(await digest(sent), await digest(env.DEVICE_KEY));
}

async function limited(request: Request, env: Env, scope: string): Promise<boolean> {
  const ip = request.headers.get("CF-Connecting-IP") ?? "unknown";
  return !(await env.LIMITER.limit({ key: `${scope}:${ip}` })).success;
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    const parts = url.pathname.split("/").filter(Boolean);
    const method = request.method;

    if (method === "GET" && url.pathname === "/privacy") return html(privacyPage);

    // Guest's phone: the upload page and the upload itself.
    if (parts[0] === "u" && ID.test(parts[1] ?? "")) {
      if (await limited(request, env, "guest")) return json({ error: "slow-down" }, 429);
      const id = parts[1];
      const session = env.SESSIONS.getByName(id);
      if (method === "GET" && parts.length === 2) {
        return html(uploadPage((await session.status()) !== null), 200);
      }
      if (method === "PUT" && parts.length === 3 && parts[2] === "photo") {
        const length = Number(request.headers.get("Content-Length"));
        if (!Number.isInteger(length) || length <= 0) return json({ error: "length-required" }, 411);
        if (length > MAX_BYTES) return json({ error: "too-large" }, 413);
        if (request.headers.get("Content-Type") !== "image/jpeg") return json({ error: "not-a-photo" }, 415);
        const begin = await session.beginUpload();
        if (begin === "gone") return json({ error: "expired" }, 404);
        if (begin === "too-many") return json({ error: "too-many" }, 429);
        const bytes = await request.arrayBuffer();
        const head = new Uint8Array(bytes.slice(0, 3));
        if (bytes.byteLength > MAX_BYTES || head[0] !== 0xff || head[1] !== 0xd8 || head[2] !== 0xff) {
          return json({ error: "not-a-photo" }, 415);
        }
        let allowed = false;
        try {
          allowed = await moderate(bytes, env);
        } catch (error) {
          console.error(JSON.stringify({ message: "moderation failed", error: String(error) }));
          return json({ error: "try-again" }, 503);
        }
        if (!allowed) return json({ error: "rejected" }, 422);
        if (!(await session.savePhoto(bytes))) return json({ error: "expired" }, 404);
        return json({ ok: true });
      }
      return json({ error: "not-found" }, 404);
    }

    // The iPad: create a link, wait for the photo, collect it, delete it.
    if (parts[0] === "api" && parts[1] === "sessions") {
      if (!env.DEVICE_KEY) return json({ error: "not-configured" }, 503);
      if (!(await fromDevice(request, env))) {
        if (await limited(request, env, "auth")) return json({ error: "slow-down" }, 429);
        return json({ error: "unauthorized" }, 401);
      }
      if (method === "POST" && parts.length === 2) {
        const id = btoa(String.fromCharCode(...crypto.getRandomValues(new Uint8Array(16))))
          .replace(/\+/g, "-").replace(/\//g, "_").slice(0, 22);
        // SESSION_SECONDS can be overridden with --var so tests can watch a link expire.
        const seconds = Number((env as { SESSION_SECONDS?: string }).SESSION_SECONDS) || SESSION_SECONDS;
        const expiresAt = Date.now() + seconds * 1000;
        await env.SESSIONS.getByName(id).create(id, expiresAt);
        return json({ id, url: `${url.origin}/u/${id}`, expiresAt: new Date(expiresAt).toISOString() }, 201);
      }
      const id = parts[2] ?? "";
      if (!ID.test(id)) return json({ error: "not-found" }, 404);
      const session = env.SESSIONS.getByName(id);
      if (method === "GET" && parts.length === 3) {
        const state = await session.status();
        return state ? json({ status: state }) : json({ error: "expired" }, 404);
      }
      if (method === "GET" && parts.length === 4 && parts[3] === "photo") {
        const photo = (await session.status()) === "ready" ? await env.PHOTOS.get(photoKey(id)) : null;
        if (!photo) return json({ error: "not-found" }, 404);
        return new Response(photo.body, { headers: { ...headers, "Content-Type": "image/jpeg" } });
      }
      if (method === "DELETE" && parts.length === 3) {
        await session.destroy();
        return new Response(null, { status: 204, headers });
      }
    }

    return json({ error: "not-found" }, 404);
  },
} satisfies ExportedHandler<Env>;
