// Offline verification harness: loads the built app, records every network request,
// and fails if the page talks to anything other than the local backend.
import { chromium } from "playwright";
import fs from "node:fs";

const BASE = process.env.BASE_URL || "http://127.0.0.1:8089";
const OUT = process.env.OUT_DIR || "C:/Users/lupengfei/work/run/verify";

fs.mkdirSync(OUT, { recursive: true });

const browser = await chromium.launch({
  executablePath: process.env.PW_CHROMIUM || undefined,
});
const context = await browser.newContext({ viewport: { width: 1440, height: 900 } });
const page = await context.newPage();

const external = [];
const failed = [];
const consoleErrors = [];

page.on("request", (req) => {
  try {
    const u = new URL(req.url());
    if (!["127.0.0.1", "localhost", "::1"].includes(u.hostname)) {
      external.push(`${req.method()} ${req.url()}`);
    }
  } catch {
    /* data:, blob: */
  }
});
page.on("requestfailed", (req) => failed.push(`${req.url()} :: ${req.failure()?.errorText}`));
page.on("console", (msg) => {
  if (msg.type() === "error") consoleErrors.push(msg.text());
});

async function shoot(name) {
  await page.screenshot({ path: `${OUT}/${name}.png`, fullPage: false });
}

// 1. home page
await page.goto(`${BASE}/`, { waitUntil: "networkidle", timeout: 90_000 });
await page.waitForTimeout(1500);
await shoot("01-home");
console.log("home title:", await page.title());

// 2. the text editor route (this is the screen the caret fix applies to)
await page.goto(`${BASE}/pdf-text-editor`, { waitUntil: "networkidle", timeout: 90_000 });
await page.waitForTimeout(2500);
await shoot("02-text-editor");
console.log("text editor url:", page.url());

// 3. a couple of tool pages to prove the SPA routes + API contract work offline
for (const [i, route] of ["/merge-pdf", "/compress-pdf", "/ocr-pdf"].entries()) {
  await page.goto(`${BASE}${route}`, { waitUntil: "networkidle", timeout: 90_000 });
  await page.waitForTimeout(1200);
  await shoot(`0${i + 3}-${route.replaceAll("/", "")}`);
}

// 4. backend status through the same origin the UI uses
const status = await page.evaluate(async () => {
  const r = await fetch("/api/v1/info/status");
  return { code: r.status, body: await r.text() };
});
console.log("api status:", JSON.stringify(status));

await browser.close();

const report = { external, failed, consoleErrors };
fs.writeFileSync(`${OUT}/report.json`, JSON.stringify(report, null, 2));
console.log("EXTERNAL REQUESTS:", external.length ? external : "none");
console.log("FAILED REQUESTS:", failed.length ? failed : "none");
console.log("CONSOLE ERRORS:", consoleErrors.length ? consoleErrors.slice(0, 5) : "none");
if (external.length > 0) process.exitCode = 2;
