import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { realpathSync } from "node:fs";
import { createRequire } from "node:module";
import { join } from "node:path";

const [url, output, recordingID, offset = "2", summary = "校验失败"] = process.argv.slice(2);
const require = createRequire(import.meta.url);
let chromium;
try {
  ({ chromium } = require("playwright"));
} catch {
  const entry = realpathSync(execFileSync("which", ["playwright-cli"], { encoding: "utf8" }).trim());
  ({ chromium } = createRequire(entry)("playwright"));
}

const browser = await chromium.launch({ channel: "chrome", headless: true });
try {
  const page = await browser.newPage({ viewport: { width: 1240, height: 960 } });
  const state = await (await page.request.get(`${url}/api/state`)).json();
  const zh = state.language === "zh-Hans";
  await page.goto(url);
  if (recordingID) {
    await page.waitForFunction(() => document.querySelector("#live").naturalWidth > 0);
  } else {
    await page.getByText(zh ? "启用 offstage 虚拟屏后显示画面。" : "Enable the offstage virtual display to see the preview.").waitFor();
  }
  const archive = page.locator("#archive-list");
  const recording = recordingID ? archive.locator(`button[data-recording="${recordingID}"]`) : archive.getByRole("button").first();
  await recording.click();
  const step = page.getByRole("button", { name: new RegExp(summary) });
  await step.click();
  const seconds = Math.floor(Number(offset));
  const timecode = `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
  await page.getByText(`${zh ? "已跳到" : "Jumped to"} ${timecode} · ${summary}`).waitFor();
  assert.match(await page.getByRole("link", { name: zh ? "查看当时的完整截图" : "View full screenshot" }).getAttribute("href"), /^\/media\/step\//);
  const video = page.locator("video");
  await page.waitForFunction(target => {
    const video = document.querySelector("video");
    return !video.seeking && video.currentTime >= target - 0.05 && video.readyState >= 2;
  }, Number(offset));
  await video.evaluate(element => element.pause());
  const width = await step.locator("img").evaluate(async image => {
    await image.decode();
    return image.naturalWidth;
  });
  if (recordingID) assert.ok(width > 0);
  else assert.equal(width, 320);
  await page.screenshot({ path: join(output, "desktop.png"), fullPage: true });

  if (recordingID) {
    console.log("真机工作台实时画面、录像回放和步骤跳转通过。");
  } else {
    const narrow = await browser.newPage({ viewport: { width: 375, height: 812 } });
    await narrow.goto(url);
    await narrow.locator("#archive-list button").first().waitFor();
    assert.equal(await narrow.evaluate(() => document.documentElement.scrollWidth), 375);
    await narrow.screenshot({ path: join(output, "narrow.png"), fullPage: true });
    // Simulate a language change in the App while the workbench stays open.
    const nextLanguage = zh ? "en" : "zh-Hans";
    await page.route("**/api/state", route => route.fulfill({ json: { ...state, language: nextLanguage } }));
    await page.getByRole("heading", { name: zh ? "Live Preview" : "实时画面" }).waitFor();
    await page.getByText(`${zh ? "Jumped to" : "已跳到"} ${timecode} · ${summary}`).waitFor();
    assert.equal(await page.locator("html").getAttribute("lang"), nextLanguage);
    console.log("工作台回放、按步骤跳转和窄屏布局通过。");
  }
} finally {
  await browser.close();
}
