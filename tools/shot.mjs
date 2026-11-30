// Headless captures of the web build (no window on screen).
//   node build/shot/shot.mjs "play&tour=1&hour=12" out_prefix [timeout_s]
// Serves build/web, opens it in Playwright's headless Chromium (SwiftShader WebGL), saves a
// PNG every time the game prints "[pose] <name>", and the console log to <prefix>.log.
import { chromium } from "playwright-core";
import http from "node:http";
import fs from "node:fs";
import path from "node:path";

const root = path.resolve(path.dirname(new URL(import.meta.url).pathname), "../web");
const [query = "play", prefix = "/tmp/ula", tmo = "120"] = process.argv.slice(2);
const types = { ".html": "text/html", ".js": "text/javascript", ".wasm": "application/wasm", ".pck": "application/octet-stream", ".png": "image/png" };
const srv = http.createServer((req, res) => {
  const f = path.join(root, decodeURIComponent(req.url.split("?")[0]) === "/" ? "index.html" : decodeURIComponent(req.url.split("?")[0]));
  if (!f.startsWith(root) || !fs.existsSync(f)) { res.writeHead(404); return res.end(); }
  res.writeHead(200, { "Content-Type": types[path.extname(f)] || "application/octet-stream",
    "Cross-Origin-Opener-Policy": "same-origin", "Cross-Origin-Embedder-Policy": "require-corp" });
  fs.createReadStream(f).pipe(res);
}).listen(0);
const port = srv.address().port;
const exe = `${process.env.HOME}/Library/Caches/ms-playwright/chromium_headless_shell-1243/chrome-headless-shell-mac-arm64/chrome-headless-shell`;
const browser = await chromium.launch({ executablePath: exe, args: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"] });
const page = await browser.newPage({ viewport: { width: 1280, height: 720 } });
const log = [];
let n = 0, done = false;
const pending = [];
page.on("console", async (m) => {
  const t = m.text();
  log.push(t);
  const mm = t.match(/\[pose\] (\S+)/);
  if (mm) { const pr = page.screenshot({ path: `${prefix}_${mm[1]}.png`, timeout: 90000 }); pending.push(pr); await pr; n++; console.log("shot", mm[1]); }
  if (t.includes("[tour] done")) done = true;
  if (/SCRIPT ERROR|ERROR:/.test(t)) console.log(t);
});
await page.goto(`http://localhost:${port}/index.html?${query}`);
const t0 = Date.now();
while (!done && Date.now() - t0 < Number(tmo) * 1000) await new Promise((r) => setTimeout(r, 500));
await Promise.allSettled(pending);
if (n === 0) await page.screenshot({ path: `${prefix}_final.png`, timeout: 90000 });
fs.writeFileSync(`${prefix}.log`, log.join("\n"));
await browser.close(); srv.close();
console.log(`shots ${n}, ${((Date.now() - t0) / 1000).toFixed(0)} s`);
