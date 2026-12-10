// The window's own keys; the picture in it has none.
addEventListener("keydown", e => {
  const m = e.metaKey && e.key === "w" || e.altKey && e.key === "F4" ? "close" : e.metaKey && e.key === "m" ? "minimize" : "";
  if (!m) return;
  e.preventDefault();
  window.webkit?.messageHandlers?.tool?.postMessage(m);
});
