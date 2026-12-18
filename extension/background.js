const API = "http://127.0.0.1:8787/v1/message";

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.create({ id: "quick", title: "Search with Claude", contexts: ["selection"] });
  chrome.contextMenus.create({ id: "context", title: "Search with Claude with more context", contexts: ["selection"] });
});

// Right-click -> tell the page which mode was chosen.
chrome.contextMenus.onClicked.addListener((info, tab) => {
  if (!tab?.id) return;
  chrome.tabs.sendMessage(tab.id, { type: "open", mode: info.menuItemId, selection: info.selectionText });
});

// Page asks a question -> POST it, then GET the conversation and return the latest reply.
chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  if (msg.type !== "ask") return;
  (async () => {
    try {
      const post = await fetch(API, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ text: msg.text, conversationId: msg.conversationId }),
      });
      const posted = await post.json();
      if (!post.ok) throw new Error(posted.error ?? `HTTP ${post.status}`);

      const get = await fetch(`${API}/${posted.conversationId}`);
      const convo = await get.json();
      if (!get.ok) throw new Error(convo.error ?? `HTTP ${get.status}`);

      const last = convo.messages.at(-1);
      sendResponse({ ok: true, conversationId: convo.conversationId, reply: last?.text ?? "" });
    } catch (err) {
      sendResponse({ ok: false, error: String(err.message ?? err) });
    }
  })();
  return true; // keep the channel open for the async response
});
