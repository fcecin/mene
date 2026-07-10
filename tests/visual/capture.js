// Load a Mene page, wait for the panel, let live widgets accumulate, screenshot
// (viewport + full page).
//   node tests/visual/capture.js <url> <outPrefix> [waitMs] [W] [H]
const puppeteer = require("puppeteer-core");
const CHROME = process.env.CHROME || "/usr/bin/google-chrome";
const a = process.argv.slice(2);
const url = a[0], out = a[1] || "tests/visual/out-cap/shot";
const waitMs = parseInt(a[2] || "3500", 10);
const W = parseInt(a[3] || "1440", 10), H = parseInt(a[4] || "900", 10);
require("fs").mkdirSync(require("path").dirname(out), { recursive: true });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
(async () => {
  const b = await puppeteer.launch({ executablePath: CHROME, headless: "new",
    args: ["--no-sandbox", "--disable-setuid-sandbox", "--disable-gpu", "--disable-dev-shm-usage"],
    defaultViewport: { width: W, height: H, deviceScaleFactor: 2 } });
  const errs = [];
  try {
    const p = await b.newPage();
    p.on("console", (m) => { if (m.type() === "error") errs.push(m.text()); });
    p.on("pageerror", (e) => errs.push("pageerror: " + e.message));
    await p.goto(url, { waitUntil: "domcontentloaded", timeout: 8000 });
    await p.waitForSelector("#panel .mene-card", { timeout: 6000 }).catch(() => {});
    // --click "<button text>" clicks that button before waiting
    var ci = a.indexOf("--click");
    if (ci >= 0 && a[ci + 1]) {
      await p.evaluate((t) => {
        var el = Array.from(document.querySelectorAll("button,.mene-button,.mene-tab-btn"))
          .find((e) => (e.textContent || "").trim() === t) ||
          Array.from(document.querySelectorAll("button,.mene-button,.mene-tab-btn")).find((e) => (e.textContent || "").includes(t));
        if (el) el.click();
      }, a[ci + 1]);
    }
    await sleep(waitMs);
    await p.screenshot({ path: out + "-view.png" });
    await p.screenshot({ path: out + "-full.png", fullPage: true });
    console.log("captured " + out + "-view.png / -full.png; consoleErrors=" + JSON.stringify(errs));
  } finally { await b.close(); }
})().catch((e) => { console.error("capture error:", e.message); process.exit(1); });
