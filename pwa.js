/* Registers offline support and handles the "Install app" button on both pages. */
(function () {
  "use strict";
  if ("serviceWorker" in navigator) addEventListener("load", () => navigator.serviceWorker.register("sw.js").catch(() => {}));
  let prompt = null;
  const installed = () => matchMedia("(display-mode: standalone)").matches || navigator.standalone === true;
  const show = () => document.querySelectorAll("[data-install]").forEach(b => b.hidden = installed());
  addEventListener("beforeinstallprompt", e => { e.preventDefault(); prompt = e; show(); });
  addEventListener("appinstalled", () => { prompt = null; show(); });
  document.addEventListener("click", async e => {
    if (!e.target.closest("[data-install]")) return;
    if (prompt) { prompt.prompt(); try { await prompt.userChoice; } catch (x) {} prompt = null; return; }
    alert(/iPhone|iPad|iPod/.test(navigator.userAgent)
      ? "On iPhone or iPad: open this page in Safari, tap the Share button, then 'Add to Home Screen'."
      : "Open your browser menu (⋮) and choose 'Install app' or 'Add to Home screen'.");
  });
  addEventListener("DOMContentLoaded", show);
})();
