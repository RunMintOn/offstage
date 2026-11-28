const byID = id => document.getElementById(id);
const live = byID("live");
const video = byID("video");
const labels = [...document.querySelectorAll("[data-zh]")].map(element => [element, element.textContent]);
const formatClock = locale => new Intl.DateTimeFormat(locale, { dateStyle: "medium", timeStyle: "short" });
const phrase = (english, chinese) => document.documentElement.lang === "zh-Hans" ? chinese : english;
let clock = formatClock(document.documentElement.lang);
let snapshot, selected, previousHistory, frameURL, pendingSeek, lastSeek;
let stateTimer, frameTimer, pollingState = false, pollingFrame = false;

function text(element, value) {
  if (element.textContent !== value) element.textContent = value;
}

function setLanguage(language) {
  if (document.documentElement.lang === language) return;
  document.documentElement.lang = language;
  clock = formatClock(language);
  for (const [element, english] of labels) text(element, phrase(english, element.dataset.zh));
  live.alt = phrase("Live preview of the offstage virtual display", "offstage 虚拟显示器实时画面");
  byID("permissions").setAttribute("aria-label", phrase("Missing permissions", "缺少权限"));
  video.setAttribute("aria-label", phrase("Virtual display recording", "虚拟屏录像回放"));
  if (lastSeek) showSeek(lastSeek);
  previousHistory = undefined;
}

function timecode(value = 0) {
  const seconds = Math.floor(value);
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
}

function clearPreview(message) {
  live.hidden = true;
  if (frameURL) URL.revokeObjectURL(frameURL);
  frameURL = undefined;
  live.removeAttribute("src");
  byID("preview-message").hidden = false;
  text(byID("preview-message"), message);
}

async function updateState() {
  if (document.hidden || pollingState) return;
  pollingState = true;
  try {
    const reply = await fetch("/api/state");
    if (!reply.ok) throw Error();
    snapshot = await reply.json();
    setLanguage(snapshot.language);
    const { display, permissions, active } = snapshot;
    const status = byID("capture-status");
    const stateLabel = {
      starting: phrase("Starting recording", "正在开始录屏"),
      recording: phrase("● Recording", "● 录制中") + ` ${timecode(active?.duration)}`,
      finishing: phrase("Saving recording", "正在保存录屏"),
    };
    status.toggleAttribute("data-recording", active?.state === "recording");
    text(status, active ? stateLabel[active.state] : phrase("Not recording", "录屏空闲"));
    text(byID("display-info"), display ? `offstage · ${display.width}×${display.height}` : phrase("Virtual display is off", "虚拟屏已停用"));
    byID("permissions").hidden = permissions.screenRecording && permissions.accessibility;
    byID("accessibility-link").hidden = permissions.accessibility;
    byID("recording-link").hidden = permissions.screenRecording;
    if (!display || !permissions.screenRecording) {
      clearPreview(display ? phrase("Grant Screen Recording access to see the preview.", "开启屏幕录制权限后显示画面。")
                           : phrase("Enable the offstage virtual display to see the preview.", "启用 offstage 虚拟屏后显示画面。"));
    } else if (live.hidden) {
      void requestFrame();
    }
    const recent = snapshot.recordings.filter(item => ["saved", "interrupted"].includes(item.state));
    const history = JSON.stringify([recent, active?.steps, snapshot.steps]);
    if (history !== previousHistory) {
      previousHistory = history;
      renderHistory(recent);
    }
  } catch {
    snapshot = undefined;
    text(byID("capture-status"), phrase("Disconnected", "连接已断开"));
    clearPreview(phrase("Waiting to reconnect to offstage.", "无法连接 offstage，正在等待重连。"));
  } finally {
    pollingState = false;
    scheduleState();
  }
}

function scheduleState() {
  clearTimeout(stateTimer);
  if (!document.hidden) stateTimer = setTimeout(updateState, 2_000);
}

async function requestFrame() {
  if (document.hidden || pollingFrame || !snapshot?.display || !snapshot.permissions.screenRecording) return;
  pollingFrame = true;
  const displayID = snapshot.display.id;
  try {
    const reply = await fetch("/api/live.jpg");
    if (!reply.ok) throw Error(await reply.text());
    const frame = await reply.blob();
    if (document.hidden || snapshot?.display?.id !== displayID) return;
    const next = URL.createObjectURL(frame);
    live.src = next;
    live.hidden = false;
    byID("preview-message").hidden = true;
    if (frameURL) URL.revokeObjectURL(frameURL);
    frameURL = next;
  } catch (error) {
    if (!document.hidden) clearPreview(error.message || phrase("Could not load the live preview.", "暂时无法读取实时画面。"));
  } finally {
    pollingFrame = false;
    clearTimeout(frameTimer);
    if (!document.hidden) frameTimer = setTimeout(requestFrame, 650);
  }
}

function renderHistory(recent) {
  const archive = byID("archive-list");
  const selectedVideo = recent.find(item => item.id === selected);
  const focusedID = archive.contains(document.activeElement) ? document.activeElement.dataset.recording : undefined;
  archive.replaceChildren();
  byID("archive-empty").hidden = recent.length !== 0;
  for (const item of recent) {
    const row = document.createElement("li");
    const button = document.createElement("button");
    button.type = "button";
    button.className = "list-item";
    button.dataset.recording = item.id;
    button.setAttribute("aria-pressed", String(selected === item.id));
    const start = document.createElement("time");
    start.dateTime = item.started;
    start.textContent = clock.format(new Date(item.started));
    const duration = document.createElement("span");
    duration.textContent = item.state === "saved" ? timecode(item.duration) : phrase("Interrupted", "已中断");
    button.append(start, duration);
    button.onclick = () => {
      selected = item.id;
      setVideo(item);
      renderHistory(recent);
    };
    row.append(button);
    archive.append(row);
    if (focusedID === item.id) button.focus({ preventScroll: true });
  }
  if (selected && !selectedVideo) {
    selected = undefined;
    setVideo();
  }
  renderSteps(selectedVideo, selectedVideo?.steps ?? [...(snapshot.active?.steps ?? []), ...snapshot.steps]);
}

function setVideo(item) {
  const player = byID("player");
  player.hidden = !item;
  if (item?.videoURL) {
    video.hidden = false;
    if (video.getAttribute("src") !== item.videoURL) {
      pendingSeek = undefined;
      lastSeek = undefined;
      byID("step-frame").hidden = true;
      video.preload = "none";
      video.setAttribute("src", item.videoURL);
      text(byID("playback-status"), "");
    }
  } else {
    pendingSeek = undefined;
    lastSeek = undefined;
    byID("step-frame").hidden = true;
    video.hidden = true;
    video.removeAttribute("src");
    video.load();
    text(byID("playback-status"), item ? phrase("This recording was interrupted.", "这段录屏已中断。") : "");
  }
}

function renderSteps(item, steps) {
  const list = byID("steps-list");
  const focus = list.contains(document.activeElement) ? document.activeElement.dataset.step : undefined;
  list.replaceChildren();
  text(byID("steps-title"), item ? phrase("Key Steps in This Recording", "这段录屏的关键步骤") : phrase("Key Steps", "关键步骤"));
  byID("steps-empty").hidden = steps.length !== 0;
  for (const step of steps) {
    const row = document.createElement("li");
    const canSeek = item?.videoURL && step.videoOffset != null;
    const entry = document.createElement(canSeek ? "button" : "a");
    entry.className = "step-entry";
    entry.dataset.step = step.imageURL;
    if (canSeek) {
      entry.type = "button";
      entry.onclick = () => {
        setVideo(item);
        pendingSeek = step;
        byID("step-frame").href = step.imageURL;
        byID("step-frame").hidden = false;
        video.preload = "auto";
        seekToStep();
        void video.play().catch(() => {});
      };
    } else {
      entry.href = step.imageURL;
      entry.target = "_blank";
      entry.rel = "noopener";
    }
    const image = new Image(60, 34);
    image.alt = "";
    image.loading = "lazy";
    image.src = step.imageURL;
    const summary = document.createElement("strong");
    summary.className = "step-label";
    summary.textContent = step.summary;
    const time = document.createElement("time");
    time.dateTime = step.time;
    time.textContent = step.videoOffset == null ? clock.format(new Date(step.time)) : timecode(step.videoOffset);
    entry.append(image, summary, time);
    row.append(entry);
    list.append(row);
    if (focus === step.imageURL) entry.focus({ preventScroll: true });
  }
}

function seekToStep() {
  if (!pendingSeek || video.readyState < 1) return;
  const step = pendingSeek;
  pendingSeek = undefined;
  video.currentTime = step.videoOffset;
  lastSeek = step;
  showSeek(step);
}

function showSeek(step) {
  text(byID("playback-status"), `${phrase("Jumped to", "已跳到")} ${timecode(step.videoOffset)} · ${step.summary}`);
}

video.addEventListener("loadedmetadata", seekToStep);
video.addEventListener("error", () => text(byID("playback-status"), phrase("The browser could not play this recording.", "浏览器无法打开这段录像。")));
document.addEventListener("visibilitychange", () => {
  clearTimeout(stateTimer);
  clearTimeout(frameTimer);
  if (!document.hidden) {
    void updateState();
    void requestFrame();
  }
});
void updateState();
