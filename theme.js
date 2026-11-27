// Runs before the stylesheet so a saved dark preference never flashes light.
(() => {
  const key = "disc-situation-theme";
  const system = window.matchMedia("(prefers-color-scheme: dark)");
  let preference = "system";
  const valid = (value) => ["light", "dark"].includes(value) ? value : "system";
  try { preference = valid(localStorage.getItem(key)); } catch {}

  function apply() {
    const dark = preference === "dark" || (preference === "system" && system.matches);
    document.documentElement.dataset.theme = dark ? "dark" : "light";
    document.querySelector('meta[name="theme-color"]')?.setAttribute("content", dark ? "#111923" : "#f3f5f7");
    const picker = document.getElementById("theme");
    if (picker) picker.value = preference;
  }
  apply();
  system.addEventListener("change", apply);
  window.addEventListener("storage", (event) => {
    if (event.key === key || event.key === null) {
      preference = valid(event.newValue);
      apply();
    }
  });
  document.addEventListener("DOMContentLoaded", () => {
    apply();
    document.getElementById("theme").addEventListener("change", (event) => {
      preference = valid(event.target.value);
      try { localStorage.setItem(key, preference); } catch {}
      apply();
    });
  });
})();
