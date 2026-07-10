// Verify (1) log stick-to-bottom: a scrolled-up position is not yanked on live updates,
// but auto-follows when pinned to the bottom; (2) table scroll container preserves its
// scroll position across renders.  node tests/visual/scroll_check.js <url>
const puppeteer = require("puppeteer-core");
const CHROME = process.env.CHROME || "/usr/bin/google-chrome";
const url = process.argv[2] || "http://127.0.0.1:8787/";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const click = (page, t) => page.evaluate((x) => { const e=[...document.querySelectorAll("button,.mene-button,.mene-tab-btn")].find(y=>(y.textContent||"").trim()===x)||[...document.querySelectorAll("button,.mene-button,.mene-tab-btn")].find(y=>(y.textContent||"").includes(x)); if(e){e.click();return true;} return false; }, t);

(async () => {
  const b = await puppeteer.launch({ executablePath: CHROME, headless: "new", args: ["--no-sandbox","--disable-setuid-sandbox","--disable-gpu","--disable-dev-shm-usage"], defaultViewport: { width: 1440, height: 900 } });
  const R = {}; const errs = [];
  try {
    const page = await b.newPage();
    page.on("console", (m) => { if (m.type()==="error") errs.push(m.text()); });
    page.on("pageerror", (e) => errs.push("pageerror: " + e.message));
    await page.goto(url, { waitUntil: "domcontentloaded", timeout: 8000 });
    await page.waitForSelector("#panel .mene-card", { timeout: 6000 });
    await click(page, "Start"); await sleep(300);
    await click(page, "Start mining"); await sleep(200);
    await click(page, "Logs"); await sleep(3200); // let the log fill past its height

    // (1) log stick-to-bottom
    R.log = await page.evaluate(async () => {
      const pre = document.querySelector("pre.mene-log");
      if (!pre) return { found:false };
      const overflowing = pre.scrollHeight > pre.clientHeight + 4;
      // scroll UP to the top and hold — should NOT be yanked back down
      pre.scrollTop = 0;
      await new Promise(r=>setTimeout(r,1400)); // several 250ms ticks add lines
      const stayedUp = pre.scrollTop < 20; // still near the top (not yanked)
      // now pin to the bottom — should auto-follow as new lines arrive
      pre.scrollTop = pre.scrollHeight;
      await new Promise(r=>setTimeout(r,1400));
      const atBottom = (pre.scrollHeight - pre.scrollTop - pre.clientHeight) <= 6;
      return { found:true, overflowing, stayedUp, atBottom, scrollHeight: pre.scrollHeight, clientHeight: pre.clientHeight };
    });

    // (2) table scroll container + preserved scroll position
    await click(page, "Explorer"); await sleep(400);
    R.table = await page.evaluate(async () => {
      const sc = document.querySelector(".mene-table-scroll");
      if (!sc) return { found:false };
      const maxH = getComputedStyle(sc).maxHeight;
      const scrollable = sc.scrollHeight > sc.clientHeight + 2;
      sc.scrollTop = 30;
      await new Promise(r=>setTimeout(r,900)); // ticks
      const preserved = Math.abs(sc.scrollTop - 30) < 8; // not reset by re-render
      const th = sc.querySelector("thead th");
      const sticky = th ? getComputedStyle(th).position : null;
      return { found:true, maxHeight: maxH, scrollable, preservedScroll: preserved, stickyHeader: sticky };
    });
    R.consoleErrors = errs;
  } finally { await b.close(); }
  console.log(JSON.stringify(R, null, 2));
})().catch((e) => { console.error("scroll_check error:", e.message); process.exit(1); });
