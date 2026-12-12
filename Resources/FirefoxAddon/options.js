"use strict";
const $ = id => document.getElementById(id);

function show(state) {
  $("status").textContent = !state.connected ? "Not connected."
    : state.paused ? "Paused: you chose another theme."
    : state.profile ? "Connected. Matching RetroMac." : "Connected. RetroMac shows no theme Firefox can match.";
  $("connect").hidden = state.connected;
  $("resume").hidden = !(state.connected && state.paused);
  $("disconnect").hidden = !state.connected;
}

// The permission is asked for here, from a click, as Firefox requires.
$("connect").addEventListener("click", async () => {
  if (!await browser.permissions.request({permissions: ["nativeMessaging"]})) return;
  show(await browser.runtime.sendMessage({type: "connect"}));
});
$("resume").addEventListener("click", async () => show(await browser.runtime.sendMessage({type: "resume"})));
$("disconnect").addEventListener("click", async () => {
  show(await browser.runtime.sendMessage({type: "disconnect"}));
  await browser.permissions.remove({permissions: ["nativeMessaging"]});
});
browser.runtime.onMessage.addListener(msg => { if (msg && msg.type === "state") show(msg.state); });
browser.runtime.sendMessage({type: "get"}).then(show);
