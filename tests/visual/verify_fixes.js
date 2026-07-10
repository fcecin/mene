// Browser checks: focus/uncommitted input survives a live re-render, tabs ARIA +
// keyboard nav, focus ring on buttons, responsive collapse at 400px.
//   node tests/visual/verify_fixes.js <url> [--shot <dir>]
const puppeteer = require("puppeteer-core");
const CHROME = process.env.CHROME || "/usr/bin/google-chrome";
const a = process.argv.slice(2);
const url = a[0] || "http://127.0.0.1:8792/";
const shotDir = a.includes("--shot") ? a[a.indexOf("--shot") + 1] : "tests/visual/out-verify";
require("fs").mkdirSync(shotDir, { recursive: true });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const clickText = (page, t) => page.evaluate((x) => {
  const el = Array.from(document.querySelectorAll("button,.mene-button,.mene-tab-btn"))
    .find((e) => (e.textContent || "").trim() === x) ||
    Array.from(document.querySelectorAll("button,.mene-button,.mene-tab-btn")).find((e) => (e.textContent || "").includes(x));
  if (el) { el.click(); return true; } return false;
}, t);

(async () => {
  const browser = await puppeteer.launch({
    executablePath: CHROME, headless: "new",
    args: ["--no-sandbox", "--disable-setuid-sandbox", "--disable-gpu", "--disable-dev-shm-usage"],
    defaultViewport: { width: 1280, height: 850 },
  });
  const out = {};
  const errors = [];
  try {
    const page = await browser.newPage();
    page.on("console", (m) => { if (m.type() === "error") errors.push(m.text()); });
    page.on("pageerror", (e) => errors.push("pageerror: " + e.message));
    await page.goto(url, { waitUntil: "domcontentloaded", timeout: 8000 });
    await page.waitForSelector("#panel .mene-card", { timeout: 6000 });
    await clickText(page, "Start");           // start the node (ticks flowing)
    await sleep(500);

    // tabs ARIA + keyboard nav
    out.c3_aria = await page.evaluate(() => {
      const strip = document.querySelector(".mene-tab-strip");
      const btns = Array.from(document.querySelectorAll(".mene-tab-btn"));
      const panel = document.querySelector(".mene-tab-panel");
      return {
        stripRole: strip && strip.getAttribute("role"),
        tabRole: btns[0] && btns[0].getAttribute("role"),
        ariaSelectedActive: btns.map((b) => b.getAttribute("aria-selected")).filter((x) => x === "true").length,
        ariaControls: !!(btns[0] && btns[0].getAttribute("aria-controls")),
        panelRole: panel && panel.getAttribute("role"),
        panelTabindex: panel && panel.getAttribute("tabindex"),
      };
    });
    await page.focus(".mene-tab-btn");
    const tabBefore = await page.evaluate(() => (document.querySelector(".mene-tab-btn.is-active") || {}).textContent);
    await page.keyboard.press("ArrowRight");
    await sleep(300);
    const tabAfter = await page.evaluate(() => (document.querySelector(".mene-tab-btn.is-active") || {}).textContent);
    out.c3_keyboard = { tabBefore, tabAfter, changed: tabBefore !== tabAfter };

    // focus ring present on buttons
    out.c5_focusRing = await page.evaluate(() => {
      const b = document.querySelector(".mene-button");
      if (!b) return null;
      b.focus();
      const cs = getComputedStyle(b);
      // :focus-visible may not trigger via .focus() alone; report outline + shadow
      return { outlineWidth: cs.outlineWidth, boxShadow: cs.boxShadow };
    });

    // uncommitted input + focus survive a live re-render
    await clickText(page, "Config");
    await sleep(300);
    await page.click('[name="block_pace_ms"]', { clickCount: 3 }); // select existing
    await page.keyboard.type("7777");                              // uncommitted edit
    const typedAt = Date.now();
    await sleep(1400);                                             // >= 2 server ticks re-render
    out.c2 = await page.evaluate(() => {
      const el = document.activeElement;
      return {
        focusedName: el && el.getAttribute && el.getAttribute("name"),
        value: el && el.value,
        stillFocused: !!(el && el.getAttribute && el.getAttribute("name") === "block_pace_ms"),
      };
    });
    out.c2.elapsedMs = Date.now() - typedAt;
    out.c2.preserved = out.c2.stillFocused && out.c2.value === "7777";
    await page.screenshot({ path: `${shotDir}/config-typing.png` });

    // responsive collapse at 400px
    await page.setViewport({ width: 400, height: 820 });
    await page.reload({ waitUntil: "domcontentloaded" });
    await page.waitForSelector("#panel .mene-card", { timeout: 6000 });
    out.c6 = await page.evaluate(() => {
      const card = document.querySelector(".mene-card");
      const main = document.querySelector(".demo-main");
      return {
        cardWidth: card ? Math.round(card.getBoundingClientRect().width) : 0,
        mainWidth: main ? Math.round(main.getBoundingClientRect().width) : 0,
        hOverflow: document.documentElement.scrollWidth > window.innerWidth + 2,
        innerWidth: window.innerWidth,
      };
    });
    out.c6.usable = out.c6.cardWidth > 300; // panel must be near-full-width, not a sliver
    await page.screenshot({ path: `${shotDir}/narrow-400.png`, fullPage: true });

    out.consoleErrors = errors;
  } finally {
    await browser.close();
  }
  console.log(JSON.stringify(out, null, 2));
})().catch((e) => { console.error("verify error:", e.message); process.exit(1); });
