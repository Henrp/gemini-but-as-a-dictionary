// States: idle -> (quick) loading -> answer -> (follow-up) loading -> answer ...
//         idle -> (context) side bar -> loading -> answer ...
let popup = null;
let sidebar = null;
let conversationId = null;
let anchorRect = null;

function closeAll() {
  popup?.remove(); sidebar?.remove();
  popup = sidebar = null; conversationId = null;
}

function selectionRect() {
  const sel = window.getSelection();
  if (!sel || sel.rangeCount === 0) return null;
  return sel.getRangeAt(0).getBoundingClientRect();
}

function ensurePopup() {
  if (popup) return popup;
  popup = document.createElement("div");
  popup.className = "cd-popup";
  popup.innerHTML = `
    <button class="cd-close" title="Close">×</button>
    <div class="cd-answer"></div>
    <form class="cd-followup">
      <input type="text" placeholder="Ask a follow-up…" />
    </form>`;
  popup.querySelector(".cd-close").onclick = closeAll;
  popup.querySelector(".cd-followup").onsubmit = (e) => {
    e.preventDefault();
    const input = e.target.querySelector("input");
    if (input.value.trim()) ask(input.value.trim());
    input.value = "";
  };
  document.body.appendChild(popup);
  const r = anchorRect ?? { left: 20, bottom: 20, right: 20 };
  popup.style.top = `${window.scrollY + r.bottom + 8}px`;
  popup.style.left = `${window.scrollX + Math.min(r.left, window.innerWidth - 380)}px`;
  return popup;
}

function ask(text) {
  const answer = ensurePopup().querySelector(".cd-answer");
  answer.textContent = "Thinking…";
  chrome.runtime.sendMessage({ type: "ask", text, conversationId }, (res) => {
    if (!res?.ok) { answer.textContent = `Error: ${res?.error ?? "no response"}`; return; }
    conversationId = res.conversationId;
    answer.textContent = res.reply;
  });
}

function openSidebar(selection) {
  sidebar = document.createElement("form");
  sidebar.className = "cd-sidebar";
  sidebar.innerHTML = `
    <div class="cd-quote"></div>
    <textarea placeholder="What do you want to know about this?"></textarea>
    <button type="submit">Ask Claude</button>`;
  sidebar.querySelector(".cd-quote").textContent = `“${selection}”`;
  sidebar.onsubmit = (e) => {
    e.preventDefault();
    const q = sidebar.querySelector("textarea").value.trim();
    if (!q) return;
    sidebar.remove(); sidebar = null;
    ask(`Highlighted text: "${selection}"\n\nQuestion: ${q}`);
  };
  document.body.appendChild(sidebar);
  sidebar.querySelector("textarea").focus();
}

chrome.runtime.onMessage.addListener((msg) => {
  if (msg.type !== "open") return;
  closeAll();
  anchorRect = selectionRect();
  if (msg.mode === "quick") ask(msg.selection);
  else openSidebar(msg.selection);
});

document.addEventListener("keydown", (e) => { if (e.key === "Escape") closeAll(); });
