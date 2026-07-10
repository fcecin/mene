// Drive headless Chrome against a running mene-serve and report layout overflow,
// computed cursors, button states, and click responsiveness (puppeteer-core).
//
//   node tests/visual/inspect.js <url> [--shot <dir>] [--settle <ms>]
const puppeteer = require("puppeteer-core");

const CHROME = process.env.CHROME || "/usr/bin/google-chrome";
const args = process.argv.slice(2);
const url = args[0] || "http://127.0.0.1:8799/";
const shotDir = (args.includes("--shot") ? args[args.indexOf("--shot") + 1] : "tests/visual/out");
const settle = parseInt((args.includes("--settle") ? args[args.indexOf("--settle") + 1] : "4000"), 10);

const fs = require("fs");
fs.mkdirSync(shotDir, { recursive: true });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// snapshot of layout + widgets, evaluated in-page
function probe() {
  const vp = { w: window.innerWidth, h: window.innerHeight };
  const body = document.body;
  const pageOverflow = {
    bodyScrollH: body.scrollHeight,
    innerH: window.innerHeight,
    overflowsViewport: body.scrollHeight > window.innerHeight + 2,
  };
  const framesEl = document.getElementById("frames");
  let frames = null;
  if (framesEl) {
    const r = framesEl.getBoundingClientRect();
    frames = {
      top: Math.round(r.top), bottom: Math.round(r.bottom), height: Math.round(r.height),
      clientH: framesEl.clientHeight, scrollH: framesEl.scrollHeight,
      scrollableWithin: framesEl.scrollHeight > framesEl.clientHeight + 2,
      bottomBeyondViewport: r.bottom > window.innerHeight + 2,
      cs_overflowY: getComputedStyle(framesEl).overflowY,
    };
  }
  const buttons = Array.from(document.querySelectorAll(".mene-button, button")).map((b) => {
    const cs = getComputedStyle(b);
    const r = b.getBoundingClientRect();
    const attrs = {};
    for (const a of b.attributes) attrs[a.name] = a.value;
    return {
      text: (b.textContent || "").trim(),
      disabledAttr: b.disabled,
      cursor: cs.cursor,
      pointerEvents: cs.pointerEvents,
      opacity: cs.opacity,
      on: attrs["data-mene-on"] || attrs["data-on"] || null,
      rect: { x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.width), h: Math.round(r.height) },
    };
  });
  // stat tiles: label -> value
  const stats = {};
  document.querySelectorAll(".mene-stat").forEach((s) => {
    const lab = (s.querySelector(".mene-stat-label") || {}).textContent;
    const val = (s.querySelector(".mene-stat-val") || {}).textContent;
    if (lab) stats[lab.trim()] = (val || "").trim();
  });
  return { vp, pageOverflow, frames, buttons, stats };
}

(async () => {
  const browser = await puppeteer.launch({
    executablePath: CHROME,
    headless: "new",
    args: ["--no-sandbox", "--disable-setuid-sandbox", "--disable-gpu", "--disable-dev-shm-usage"],
    defaultViewport: { width: 1366, height: 850 },
  });
  const report = { url };
  try {
    const page = await browser.newPage();
    const consoleErrors = [];
    page.on("console", (m) => { if (m.type() === "error") consoleErrors.push(m.text()); });
    page.on("pageerror", (e) => consoleErrors.push("pageerror: " + e.message));

    await page.goto(url, { waitUntil: "domcontentloaded", timeout: 8000 });
    // wait for the extension's first render
    await page.waitForSelector("#panel .mene-card, #panel [class^=mene-]", { timeout: 6000 });

    report.initial = await page.evaluate(probe);
    await page.screenshot({ path: `${shotDir}/01-initial.png`, fullPage: false });

    // click "Start" and time the state change
    const clickInfo = await page.evaluate(() => {
      const btns = Array.from(document.querySelectorAll(".mene-button, button"));
      const start = btns.find((b) => /start/i.test((b.textContent || "")) && !b.disabled)
                 || btns.find((b) => /start/i.test((b.textContent || "")));
      if (!start) return { found: false };
      const before = {};
      document.querySelectorAll(".mene-stat").forEach((s) => {
        const l = (s.querySelector(".mene-stat-label") || {}).textContent;
        const v = (s.querySelector(".mene-stat-val") || {}).textContent;
        if (l) before[l.trim()] = (v || "").trim();
      });
      window.__before = before;
      window.__t0 = performance.now();
      start.click();
      return { found: true, disabledWhenClicked: start.disabled, text: (start.textContent || "").trim() };
    });

    let responded = { changed: false, elapsedMs: null };
    if (clickInfo.found && !clickInfo.disabledWhenClicked) {
      try {
        await page.waitForFunction(() => {
          const now = {};
          document.querySelectorAll(".mene-stat").forEach((s) => {
            const l = (s.querySelector(".mene-stat-label") || {}).textContent;
            const v = (s.querySelector(".mene-stat-val") || {}).textContent;
            if (l) now[l.trim()] = (v || "").trim();
          });
          const b = window.__before || {};
          for (const k in now) if (now[k] !== b[k]) { window.__elapsed = performance.now() - window.__t0; return true; }
          // or a Stop button became enabled
          const stop = Array.from(document.querySelectorAll(".mene-button,button")).find((x) => /stop/i.test(x.textContent || ""));
          if (stop && !stop.disabled) { window.__elapsed = performance.now() - window.__t0; return true; }
          return false;
        }, { timeout: 2500, polling: 30 });
        responded.changed = true;
        responded.elapsedMs = Math.round(await page.evaluate(() => window.__elapsed));
      } catch (e) { responded.changed = false; }
    }
    report.click = { ...clickInfo, ...responded };
    await page.screenshot({ path: `${shotDir}/02-after-click.png`, fullPage: false });

    // let live-push ticks accumulate, then re-check overflow
    await sleep(settle);
    report.afterSettle = await page.evaluate(probe);
    await page.screenshot({ path: `${shotDir}/03-after-settle.png`, fullPage: false });
    // full-page shot captures growth beyond the viewport
    await page.screenshot({ path: `${shotDir}/04-fullpage.png`, fullPage: true });

    report.consoleErrors = consoleErrors;
  } finally {
    await browser.close();
  }
  console.log(JSON.stringify(report, null, 2));
})().catch((e) => { console.error("inspect error:", e.message); process.exit(1); });
