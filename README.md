# Claude but as a dictionary

Highlight text → right-click → ask Claude.

- **Search with Claude**: sends the highlighted text alone.
- **Search with Claude with more context**: opens a side bar to type your own question about the highlight.

The answer shows in a small popup next to the highlight, with a follow-up box below it.

## Run

1. `cp .env.example .env` and put your Anthropic API key in it.
2. `cd server && npm install && npm start` (listens on http://127.0.0.1:8787)
3. Chrome → `chrome://extensions` → Developer mode → **Load unpacked** → pick `extension/`.

## Endpoints (local server)

- `POST /v1/message` `{ text, conversationId? }` → `{ conversationId }`: sends the message to Claude (Messages API) and stores the reply.
- `GET /v1/message/:conversationId` → `{ conversationId, messages: [{ role, text }] }`

Conversations are kept in memory and are lost when the server restarts.
