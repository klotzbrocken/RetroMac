"use strict";
// RetroMac Match. RetroMac sends {version, profile, active} through its native messaging host
// and nothing else: no URLs, tab titles or history go either way. This script applies the
// matching theme, releases it when RetroMac's theme goes off, and stops following when the
// user picks another theme. Nothing is sent back.

const HOST = "com.retromac.firefox";
let themes = null;
let port = null;
let applied = null;      // the profile RetroMac's theme is showing, null when Firefox has its own
let state = {connected: false, paused: false, profile: null};

function same(a, b) {
  return a && b && ["frame", "toolbar", "tab_selected"].every(k => String(a[k]).toLowerCase() === String(b[k]).toLowerCase());
}

async function apply(profile) {
  if (profile === applied) return;                  // the same profile again: nothing to do
  if (profile && themes[profile]) {
    applied = profile;
    await browser.theme.update(themes[profile]);
  } else {
    release();
  }
}

// Only a theme RetroMac still controls is given up; theme.reset falls back to Firefox's default.
function release() {
  if (applied === null) return;
  applied = null;
  browser.theme.reset();
}

function onMessage(msg) {
  if (!msg || msg.version !== 1) return;
  state.profile = msg.active ? msg.profile : null;
  if (!state.paused) apply(state.profile);
  broadcast();
}

function connect() {
  if (port) return;
  port = browser.runtime.connectNative(HOST);
  state.connected = true;
  port.onMessage.addListener(onMessage);
  port.onDisconnect.addListener(() => {
    // RetroMac gone or the host refused: the theme stays as it is, nothing flashes.
    port = null;
    state.connected = false;
    broadcast();
  });
  broadcast();
}

function disconnect() {
  if (port) port.disconnect();
  port = null;
  state.connected = false;
  release();
  broadcast();
}

function broadcast() {
  browser.runtime.sendMessage({type: "state", state}).catch(() => {});
}

// Another theme chosen by the user (Add-ons and themes): stop following until "Resume".
browser.theme.onUpdated.addListener(({theme, windowId}) => {
  if (windowId !== undefined || applied === null) return;
  if (!same(theme && theme.colors, themes[applied].colors)) {
    applied = null;
    state.paused = true;
    browser.storage.local.set({paused: true});
    broadcast();
  }
});

browser.runtime.onMessage.addListener(async (msg) => {
  switch (msg && msg.type) {
    case "get": return state;
    case "connect":
      state.paused = false;
      await browser.storage.local.set({paused: false});
      connect();
      if (state.profile) await apply(state.profile);
      return state;
    case "resume":
      state.paused = false;
      await browser.storage.local.set({paused: false});
      await apply(state.profile);
      return state;
    case "disconnect":
      disconnect();
      return state;
  }
});

browser.permissions.onRemoved.addListener(({permissions}) => {
  if (permissions && permissions.includes("nativeMessaging")) disconnect();
});

(async () => {
  themes = await (await fetch(browser.runtime.getURL("themes.json"))).json();
  state.paused = (await browser.storage.local.get("paused")).paused === true;
  if (await browser.permissions.contains({permissions: ["nativeMessaging"]})) connect();
})();
