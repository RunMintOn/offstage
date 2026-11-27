const byID = id => document.getElementById(id);
const live = byID("live");
const video = byID("video");
const clock = new Intl.DateTimeFormat(undefined, { dateStyle: "medium", timeStyle: "short" });
let snapshot, selected, previousHistory, frameURL, pendingSeek;
let stateTimer, frameTimer, pollingState = false, pollingFrame = false;

function text(element, value) {
  if (element.textContent !== value) element.textContent = value;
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
    const { display, permissions, active } = snapshot;
    const status = byID("capture-status");
    const stateLabel = {
      starting: "正在开始录屏",
      recording: `● 录制中 ${timecode(active?.duration)}`,
      finishing: "正在保存录屏",
    };
    status.toggleAttribute("data-recording", active?.state === "recording");
    text(status, active ? stateLabel[active.state] : "录屏空闲");
    text(byID("display-info"), display ? `offstage · ${display.width}×${display.height}` : "虚拟屏已停用");
    byID("permissions").hidden = permissions.screenRecording && permissions.accessibility;
    byID("accessibility-link").hidden = permissions.accessibility;
    byID("recording-link").hidden = permissions.screenRecording;
    if (!display || !permissions.screenRecording) {
      clearPreview(display ? "开启屏幕录制权限后显示画面。" : "启用 offstage 虚拟屏后显示画面。");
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
    text(byID("capture-status"), "连接已断开");
    clearPreview("无法连接 offstage，正在等待重连。");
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
    if (!document.hidden) clearPreview(error.message || "暂时无法读取实时画面。");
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
    duration.textContent = item.state === "saved" ? timecode(item.duration) : "已中断";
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
      byID("step-frame").hidden = true;
      video.preload = "none";
      video.setAttribute("src", item.videoURL);
      text(byID("playback-status"), "");
    }
  } else {
    pendingSeek = undefined;
    byID("step-frame").hidden = true;
    video.hidden = true;
    video.removeAttribute("src");
    video.load();
    text(byID("playback-status"), item?.error ?? "");
  }
}

function renderSteps(item, steps) {
  const list = byID("steps-list");
  const focus = list.contains(document.activeElement) ? document.activeElement.dataset.step : undefined;
  list.replaceChildren();
  text(byID("steps-title"), item ? "这段录屏的关键步骤" : "关键步骤");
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
  text(byID("playback-status"), `已跳到 ${timecode(step.videoOffset)} · ${step.summary}`);
}

video.addEventListener("loadedmetadata", seekToStep);
video.addEventListener("error", () => text(byID("playback-status"), "浏览器无法打开这段录像。"));
document.addEventListener("visibilitychange", () => {
  clearTimeout(stateTimer);
  clearTimeout(frameTimer);
  if (!document.hidden) {
    void updateState();
    void requestFrame();
  }
});
void updateState();
