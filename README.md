# Claude but as a dictionary

Highlight text → right-click → ask Claude.

## Mac app (works in every app)

A menu bar app, like AltTab: no dock icon, starts at login. It is a small native Swift app that does nothing until you press the shortcut. It uses Google's Gemini API (free tier, model `gemini-3.5-flash-lite`), so the Node server isn't needed.

```sh
./mac/build.sh install    # builds, copies to /Applications, launches
```

First launch asks for a free Gemini API key from https://aistudio.google.com/apikey (stored in the keychain) and for Accessibility access, which it needs to read the highlighted text.

**Privacy:** on Gemini's free tier, Google may use what you send to improve its products. Don't look up text you wouldn't want Google to see.

- **⌃⌥D**: explain the highlighted text.
- **⌃⌥⇧D**: type your own question about it.
- **Right-click → Services → Search with Claude**: works without Accessibility. If it's missing, turn it on in System Settings → Keyboard → Keyboard Shortcuts → Services.

Toggle **Launch at Login** from the menu bar icon. `mac/build/ClaudeDictionary.zip` is a copy you can share. It's signed only for your own Mac, so on another Mac you right-click → Open the first time. After a rebuild, macOS may ask for Accessibility access again.

## Chrome extension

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

## Start automatically at login (macOS)

After step 1 above, run:

```sh
./scripts/install-mac.sh     # installs a LaunchAgent: starts at login, restarts on crash
./scripts/uninstall-mac.sh   # removes it
```

Logs go to `~/Library/Logs/claude-dictionary.log`. The idle server uses about 40 MB of RAM and almost no CPU. Re-run the installer if you move the folder or change Node versions, because the LaunchAgent stores absolute paths to both.

The extension needs no extra setup: Chrome reloads unpacked extensions on every launch.
