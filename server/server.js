// Minimal local backend: keeps the API key out of the browser extension.
//   POST /v1/message          { text, conversationId? } -> { conversationId }
//   GET  /v1/message/:id                                 -> { conversationId, messages: [{role, text}] }
import http from "node:http";
import crypto from "node:crypto";
import Anthropic from "@anthropic-ai/sdk";

const client = new Anthropic(); // reads ANTHROPIC_API_KEY from .env
const PORT = Number(process.env.PORT ?? 8787);
const SYSTEM =
  "You are a pocket dictionary and explainer. The user highlighted text on a web page. " +
  "Answer concisely (a few sentences) so it fits in a small popup. Use plain text.";

/** @type {Map<string, import("@anthropic-ai/sdk").default.Beta.BetaMessageParam[]>} */
const conversations = new Map();
const MAX_CONVERSATIONS = 50; // oldest are dropped so memory stays flat when running all day

function send(res, status, body) {
  res.writeHead(status, { "Content-Type": "application/json" });
  res.end(JSON.stringify(body));
}

async function readJson(req) {
  let raw = "";
  for await (const chunk of req) raw += chunk;
  return raw ? JSON.parse(raw) : {};
}

function textOf(content) {
  if (typeof content === "string") return content;
  return content.filter((b) => b.type === "text").map((b) => b.text).join("");
}

async function handlePost(req, res) {
  const { text, conversationId } = await readJson(req);
  if (typeof text !== "string" || !text.trim()) return send(res, 400, { error: "text is required" });

  const id = conversationId && conversations.has(conversationId) ? conversationId : crypto.randomUUID();
  const history = conversations.get(id) ?? [];
  history.push({ role: "user", content: text });

  try {
    const response = await client.beta.messages.create({
      model: "claude-opus-5-5",
      max_tokens: 16000,
      output_config: { effort: "low" },
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      system: SYSTEM,
      messages: history,
    });
    // Keep the full content (thinking/fallback blocks) so follow-ups replay correctly.
    history.push({ role: "assistant", content: response.content });
    conversations.delete(id); // re-insert so Map order = least recently used first
    conversations.set(id, history);
    while (conversations.size > MAX_CONVERSATIONS) conversations.delete(conversations.keys().next().value);
    send(res, 200, { conversationId: id, stopReason: response.stop_reason });
  } catch (err) {
    history.pop();
    if (err instanceof Anthropic.AuthenticationError) return send(res, 401, { error: "Invalid ANTHROPIC_API_KEY" });
    if (err instanceof Anthropic.RateLimitError) return send(res, 429, { error: "Rate limited, try again shortly" });
    if (err instanceof Anthropic.APIError) return send(res, err.status ?? 502, { error: err.message });
    throw err;
  }
}

function handleGet(res, id) {
  const history = conversations.get(id);
  if (!history) return send(res, 404, { error: "conversation not found" });
  send(res, 200, {
    conversationId: id,
    messages: history.map((m) => ({ role: m.role, text: textOf(m.content) })),
  });
}

http
  .createServer(async (req, res) => {
    try {
      const url = new URL(req.url, `http://${req.headers.host}`);
      if (req.method === "POST" && url.pathname === "/v1/message") return await handlePost(req, res);
      const m = url.pathname.match(/^\/v1\/message\/([\w-]+)$/);
      if (req.method === "GET" && m) return handleGet(res, m[1]);
      send(res, 404, { error: "not found" });
    } catch (err) {
      console.error(err);
      send(res, 500, { error: "internal error" });
    }
  })
  .listen(PORT, "127.0.0.1", () => console.log(`Listening on http://127.0.0.1:${PORT}`));
