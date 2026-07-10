// Drive headless Chrome across every demo tab: tab switching, table row-click
// selection (off-by-one check), config form submit round-trip, narrow viewport.
// Prints a JSON report.
//   node tests/visual/interact.js <url> [--shot <dir>]
const puppeteer = require("puppeteer-core");
const CHROME = process.env.CHROME || "/usr/bin/google-chrome";
const args = process.argv.slice(2);
const url = args[0] || "http://127.0.0.1:8791/";
const shotDir = args.includes("--shot") ? args[args.indexOf("--shot") + 1] : "tests/visual/out-interact";
require("fs").mkdirSync(shotDir, { recursive: true });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function clickByText(page, text, sel) {
  return page.evaluate((t, s) => {
    const els = Array.from(document.querySelectorAll(s || "button, .mene-button, [role=tab]"));
    const el = els.find((e) => (e.textContent || "").trim() === t) || els.find((e) => (e.textContent || "").includes(t));
    if (!el) return false; el.click(); return true;
  }, text, sel);
}

(async () => {
  const browser = await puppeteer.launch({
    executablePath: CHROME, headless: "new",
    args: ["--no-sandbox", "--disable-setuid-sandbox", "--disable-gpu", "--disable-dev-shm-usage"],
    defaultViewport: { width: 1280, height: 850 },
  });
  const report = { url, tabs: {}, findings: [] };
  const errors = [];
  try {
    const page = await browser.newPage();
    page.on("console", (m) => { if (m.type() === "error") errors.push(m.text()); });
    page.on("pageerror", (e) => errors.push("pageerror: " + e.message));
    await page.goto(url, { waitUntil: "domcontentloaded", timeout: 8000 });
    await page.waitForSelector("#panel .mene-card", { timeout: 6000 });

    // start the node (ticks flowing)
    await clickByText(page, "Start");
    await sleep(600);

    // visit each tab, screenshot, check overflow + console
    for (const tab of ["Overview", "Explorer", "Peers", "Config", "Logs"]) {
      await clickByText(page, tab);
      await sleep(250);
      const m = await page.evaluate(() => ({
        hOverflow: document.documentElement.scrollWidth > window.innerWidth + 2,
        vBodyGrew: document.body.scrollHeight > window.innerHeight + 2,
        panelHtmlLen: (document.getElementById("panel") || {}).innerHTML?.length || 0,
      }));
      report.tabs[tab] = m;
      await page.screenshot({ path: `${shotDir}/tab-${tab}.png` });
      if (m.hOverflow) report.findings.push(`[layout] horizontal overflow on ${tab} tab`);
    }

    // Explorer: table row-click must select the matching block (off-by-one check)
    await clickByText(page, "Explorer");
    await sleep(250);
    const rowCheck = await page.evaluate(async () => {
      const rows = Array.from(document.querySelectorAll(".mene-table tbody tr"));
      if (rows.length < 2) return { ok: false, why: "no rows" };
      const target = rows[1]; // second display row
      const shownHeight = (target.querySelector("td") || {}).textContent.trim();
      target.click();
      await new Promise((r) => setTimeout(r, 300));
      // detail renders a "Block #<h>" section plus a Height kv
      const body = document.getElementById("panel").textContent;
      let detailHeight = null;
      document.querySelectorAll(".mene-kv tr").forEach((tr) => {
        const tds = tr.querySelectorAll("td");
        if (tds[0] && /^Height$/.test(tds[0].textContent.trim())) detailHeight = tds[1].textContent.trim();
      });
      const titleMatch = /Block #(\d+)/.exec(body);
      return { ok: true, shownHeight, detailHeight, titleHeight: titleMatch && titleMatch[1] };
    });
    report.rowClick = rowCheck;
    if (rowCheck.ok && rowCheck.detailHeight && rowCheck.shownHeight !== rowCheck.detailHeight) {
      report.findings.push(`[demo] Explorer row-click OFF-BY-ONE: clicked row shows height ${rowCheck.shownHeight} but detail shows ${rowCheck.detailHeight}`);
    }
    await page.screenshot({ path: `${shotDir}/explorer-selected.png` });

    // Config: change fields, submit, verify Effective config round-trip
    await clickByText(page, "Config");
    await sleep(250);
    const formResult = await page.evaluate(async () => {
      const setVal = (name, v) => {
        const el = document.querySelector(`[name="${name}"]`);
        if (!el) return false;
        el.focus();
        if (el.tagName === "SELECT") { el.value = v; el.dispatchEvent(new Event("change", { bubbles: true })); }
        else { el.value = v; el.dispatchEvent(new Event("input", { bubbles: true })); }
        return true;
      };
      const set1 = setVal("block_pace_ms", "2500");
      const set2 = setVal("max_peers", "99");
      const set3 = setVal("role", "archive");
      // uncheck archive checkbox
      const cb = document.querySelector('[name="archive"]');
      const cbWas = cb ? cb.checked : null;
      if (cb && cb.checked) { cb.click(); }
      const submit = Array.from(document.querySelectorAll("button")).find((b) => /save/i.test(b.textContent));
      if (submit) submit.click();
      await new Promise((r) => setTimeout(r, 350));
      // read Effective config kv
      const eff = {};
      document.querySelectorAll(".mene-kv tr").forEach((tr) => {
        const t = tr.querySelectorAll("td");
        if (t[0] && t[1]) eff[t[0].textContent.trim()] = t[1].textContent.trim();
      });
      return { set1, set2, set3, cbWas, eff };
    });
    report.form = formResult;
    const eff = formResult.eff || {};
    if (eff.block_pace_ms !== "2500") report.findings.push(`[form] block_pace_ms did not round-trip (got ${eff.block_pace_ms})`);
    if (eff.max_peers !== "99") report.findings.push(`[form] max_peers did not round-trip (got ${eff.max_peers})`);
    if (eff.role !== "archive") report.findings.push(`[form] role select did not round-trip (got ${eff.role})`);
    if (eff.archive !== "false") report.findings.push(`[form] unchecked 'archive' did not become false (got ${eff.archive})`);
    await page.screenshot({ path: `${shotDir}/config-submitted.png` });

    // narrow viewport
    await page.setViewport({ width: 400, height: 820 });
    await page.reload({ waitUntil: "domcontentloaded" });
    await page.waitForSelector("#panel .mene-card", { timeout: 6000 });
    const narrow = await page.evaluate(() => ({
      hOverflow: document.documentElement.scrollWidth > window.innerWidth + 2,
      scrollWidth: document.documentElement.scrollWidth, innerWidth: window.innerWidth,
    }));
    report.narrow = narrow;
    if (narrow.hOverflow) report.findings.push(`[responsive] horizontal overflow at 400px (scrollWidth ${narrow.scrollWidth} > ${narrow.innerWidth}) — fixed 1fr 340px grid does not collapse`);
    await page.screenshot({ path: `${shotDir}/narrow-400.png`, fullPage: true });

    report.consoleErrors = errors;
  } finally {
    await browser.close();
  }
  console.log(JSON.stringify(report, null, 2));
})().catch((e) => { console.error("interact error:", e.message); process.exit(1); });
