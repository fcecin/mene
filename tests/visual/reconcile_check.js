// Verify in-place reconciliation: (1) a tab button keeps its DOM identity across live
// re-renders rather than being replaced; (2) a real-mouse click-storm on tabs during
// 250ms ticks lands every click.
//   node tests/visual/reconcile_check.js <url>
const puppeteer = require("puppeteer-core");
const CHROME = process.env.CHROME || "/usr/bin/google-chrome";
const url = process.argv[2] || "http://127.0.0.1:8787/";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

(async () => {
  const b = await puppeteer.launch({ executablePath: CHROME, headless: "new",
    args: ["--no-sandbox", "--disable-setuid-sandbox", "--disable-gpu", "--disable-dev-shm-usage"],
    defaultViewport: { width: 1440, height: 1000 } });
  const R = {};
  const errs = [];
  try {
    const page = await b.newPage();
    page.on("console", (m) => { if (m.type() === "error") errs.push(m.text()); });
    page.on("pageerror", (e) => errs.push("pageerror: " + e.message));
    await page.goto(url, { waitUntil: "domcontentloaded", timeout: 8000 });
    await page.waitForSelector("#panel .mene-card", { timeout: 6000 });
    await page.evaluate(() => { const e=[...document.querySelectorAll("button,.mene-button,.mene-tab-btn")].find(x=>(x.textContent||"").trim()==="Start"); if(e)e.click(); });
    await sleep(700);

    // (1) DOM identity across re-renders: stamp the current Overview tab node, wait
    // through several 250ms ticks, check whether the same node persists.
    R.identity = await page.evaluate(async () => {
      const q = () => [...document.querySelectorAll(".mene-tab-btn")].find(x => (x.textContent||"").trim()==="Overview");
      const a = q(); if (!a) return { ok:false };
      a.__mene_probe = "KEEP";
      await new Promise(r => setTimeout(r, 900)); // ~3 ticks
      const c = q();
      return { ok:true, sameNode: a === c, markSurvived: !!(c && c.__mene_probe === "KEEP") };
    });

    // (2) real-mouse click storm on tabs during live ticks — count landed switches.
    const tabs = ["Explorer", "Peers", "Config", "Logs", "Overview"];
    let attempts = 0, landed = 0;
    for (let i = 0; i < 30; i++) {
      const t = tabs[i % tabs.length];
      const box = await page.evaluate((txt) => {
        const el = [...document.querySelectorAll(".mene-tab-btn")].find(x => (x.textContent||"").trim()===txt);
        if (!el) return null; const r = el.getBoundingClientRect();
        return { x: r.x + r.width/2, y: r.y + r.height/2 };
      }, t);
      if (!box) continue;
      attempts++;
      // real mouse move/down/up; a replaced element between down and up drops the click
      await page.mouse.move(box.x, box.y);
      await page.mouse.down();
      await sleep(60); // straddle a 250ms tick boundary sometimes
      await page.mouse.up();
      await sleep(120);
      const active = await page.evaluate(() => { const a = document.querySelector(".mene-tab-btn.is-active"); return a ? (a.textContent||"").trim() : null; });
      if (active === t) landed++;
    }
    R.clickStorm = { attempts, landed, eaten: attempts - landed };
    R.consoleErrors = errs;
  } finally { await b.close(); }
  console.log(JSON.stringify(R, null, 2));
})().catch((e) => { console.error("reconcile_check error:", e.message); process.exit(1); });
