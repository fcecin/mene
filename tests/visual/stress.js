// Stress/leak pass for the live dashboard. Measures JS-heap growth, live-widget
// controller count, <canvas> count, requestAnimationFrame rate per tab (hidden-tab
// rAF waste), netgraph interaction, config focus-under-ticking, narrow reflow,
// reduced-motion. Exit 0; prints a JSON report of findings.
//   node tests/visual/stress.js <url>
const puppeteer = require("puppeteer-core");
const CHROME = process.env.CHROME || "/usr/bin/google-chrome";
const url = process.argv[2] || "http://127.0.0.1:8797/";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const clickText = (page, t) => page.evaluate((x) => {
  var el = Array.from(document.querySelectorAll("button,.mene-button,.mene-tab-btn"))
    .find((e) => (e.textContent || "").trim() === x) ||
    Array.from(document.querySelectorAll("button,.mene-button,.mene-tab-btn")).find((e) => (e.textContent || "").includes(x));
  if (el) { el.click(); return true; } return false;
}, t);

async function probe(page) {
  return page.evaluate(() => {
    var root = document.getElementById("panel");
    var ctrls = root && root.__meneControllers;
    return {
      controllers: ctrls && typeof ctrls.size === "number" ? ctrls.size : (ctrls ? Object.keys(ctrls).length : 0),
      canvases: document.querySelectorAll("canvas").length,
      liveEls: document.querySelectorAll("[data-mene-live]").length,
      nodes: document.getElementsByTagName("*").length,
    };
  });
}
async function heap(page) {
  try { await page.evaluate(() => window.gc && window.gc()); } catch (e) {}
  var m = await page.metrics();
  return m.JSHeapUsedSize;
}
async function rafRate(page, ms) {
  var a = await page.evaluate(() => window.__rafCount || 0);
  await sleep(ms);
  var b = await page.evaluate(() => window.__rafCount || 0);
  return Math.round(((b - a) / ms) * 1000);
}

(async () => {
  const browser = await puppeteer.launch({
    executablePath: CHROME, headless: "new",
    args: ["--no-sandbox", "--disable-setuid-sandbox", "--disable-gpu", "--disable-dev-shm-usage", "--js-flags=--expose-gc"],
    defaultViewport: { width: 1440, height: 1000, deviceScaleFactor: 2 },
  });
  const R = { findings: [] };
  const errs = [];
  try {
    const page = await browser.newPage();
    // count rAF calls to detect orphaned / hidden-tab animation loops
    await page.evaluateOnNewDocument(() => {
      var c = 0, o = window.requestAnimationFrame.bind(window);
      window.requestAnimationFrame = function (cb) { c++; return o(cb); };
      Object.defineProperty(window, "__rafCount", { get: function () { return c; } });
    });
    page.on("console", (m) => { if (m.type() === "error") errs.push(m.text()); });
    page.on("pageerror", (e) => errs.push("pageerror: " + e.message));

    await page.goto(url, { waitUntil: "domcontentloaded", timeout: 8000 });
    await page.waitForSelector("#panel .mene-card", { timeout: 6000 });
    await clickText(page, "Start");
    await sleep(1200);

    R.baseline = await probe(page);
    R.heapStart = await heap(page);
    R.rafOverview = await rafRate(page, 1000); // timeseries visible -> expect ~60

    // rAF rate while the timeseries tab is HIDDEN (Peers active) -> should NOT stay ~60
    await clickText(page, "Peers");
    await sleep(500);
    R.rafPeers = await rafRate(page, 1000);

    // leak loop: switch tabs many times
    R.controllerSamples = [];
    for (var i = 0; i < 40; i++) {
      await clickText(page, i % 2 === 0 ? "Overview" : "Peers");
      await sleep(120);
      if (i % 10 === 0) R.controllerSamples.push((await probe(page)).controllers);
    }
    await clickText(page, "Overview");
    await sleep(800);
    R.afterLoop = await probe(page);
    R.heapEnd = await heap(page);
    R.heapGrowthPct = Math.round(((R.heapEnd - R.heapStart) / R.heapStart) * 100);

    // netgraph interaction (Peers): drag, wheel-zoom, node click
    await clickText(page, "Peers");
    await sleep(400);
    const ng = await page.$(".mene-netgraph, [data-mene-live=netgraph] svg, #panel svg");
    if (ng) {
      const box = await ng.boundingBox();
      if (box) {
        await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
        await page.mouse.down(); await page.mouse.move(box.x + box.width / 2 + 40, box.y + box.height / 2 + 20, { steps: 5 }); await page.mouse.up();
        await page.mouse.wheel({ deltaY: -200 });
        await sleep(300);
      }
    }
    R.netgraphInteract = { found: !!ng, errorsSoFar: errs.length };

    // config input keeps focus and value under live ticking
    await clickText(page, "Config");
    await sleep(300);
    R.config = await page.evaluate(async () => {
      var f = document.querySelector('[name="block_pace_ms"]');
      if (!f) return { found: false };
      f.focus(); f.value = ""; return { found: true };
    });
    if (R.config.found) {
      await page.type('[name="block_pace_ms"]', "31337");
      await sleep(1300);
      R.config.after = await page.evaluate(() => {
        var el = document.activeElement;
        return { name: el && el.getAttribute && el.getAttribute("name"), value: el && el.value };
      });
      R.config.preserved = R.config.after.name === "block_pace_ms" && R.config.after.value === "31337";
    }

    // narrow viewport reflow
    await page.setViewport({ width: 400, height: 900, deviceScaleFactor: 2 });
    await page.reload({ waitUntil: "domcontentloaded" });
    await page.waitForSelector("#panel .mene-card", { timeout: 6000 });
    await clickText(page, "Start");
    await sleep(800);
    R.narrow = await page.evaluate(() => ({
      hOverflow: document.documentElement.scrollWidth > window.innerWidth + 2,
      scrollWidth: document.documentElement.scrollWidth, innerWidth: window.innerWidth,
    }));
    await page.screenshot({ path: "tests/visual/out-stress/narrow.png", fullPage: true }).catch(() => {});

    // reduced-motion
    await page.emulateMediaFeatures([{ name: "prefers-reduced-motion", value: "reduce" }]);
    await page.setViewport({ width: 1440, height: 900, deviceScaleFactor: 2 });
    await page.reload({ waitUntil: "domcontentloaded" });
    await page.waitForSelector("#panel .mene-card", { timeout: 6000 });
    await clickText(page, "Start");
    await sleep(800);
    R.reducedMotionRaf = await rafRate(page, 1000); // should be low (no continuous scroll tween)
    R.reducedMotionErrors = errs.length;

    // findings
    if (R.afterLoop.controllers > 4) R.findings.push("[leak] controllers grew to " + R.afterLoop.controllers + " after tab-switch loop (expected small/bounded)");
    if (R.afterLoop.canvases > 4) R.findings.push("[leak] " + R.afterLoop.canvases + " <canvas> elements after loop (expected ~1-2)");
    if (R.heapGrowthPct > 60) R.findings.push("[leak] JS heap grew " + R.heapGrowthPct + "% over the stress loop");
    if (R.rafPeers > 30) R.findings.push("[waste] rAF still ~" + R.rafPeers + "/s while the timeseries tab is HIDDEN (orphaned/hidden animation loop)");
    if (R.config.found && !R.config.preserved) R.findings.push("[C2] config input NOT preserved under live ticking: " + JSON.stringify(R.config.after));
    if (R.narrow.hOverflow) R.findings.push("[responsive] horizontal overflow at 400px (scrollWidth " + R.narrow.scrollWidth + ")");
    R.consoleErrors = errs;
    if (errs.length) R.findings.push("[console] " + errs.length + " console error(s): " + JSON.stringify(errs.slice(0, 5)));
  } finally { await browser.close(); }
  console.log(JSON.stringify(R, null, 2));
})().catch((e) => { console.error("stress error:", e.message); process.exit(1); });
