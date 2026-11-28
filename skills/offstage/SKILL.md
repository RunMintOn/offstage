---
name: offstage
description: Move, operate, capture, or return Mac app windows on offstage's virtual display. Use for offstage CLI tasks or when a task calls for working in a native Mac app without interrupting the user's physical desktop.
compatibility: Requires macOS and offstage.app with its CLI. Interacting with an app also requires a GUI tool that can target the intended window.
---

# offstage

offstage moves windows and captures the virtual display. Use your GUI tool to read and interact with an app. For CLI-only tasks, skip GUI registration. Use `offstage --help` for the full command list.

## Start with the right window

1. Run `offstage status`. If `offstage` is missing from `PATH`, use `/Applications/offstage.app/Contents/MacOS/offstage` or `$HOME/Applications/offstage.app/Contents/MacOS/offstage`, depending on where the App is installed. If the host is unavailable, open `offstage.app` or ask the user to open it. For display work, check `active` and enable the display if needed. Check Accessibility for moving and operating windows, Screen Recording for capture, and `displaysHaveSeparateSpaces` if the user needs to switch desktops during the task. Ask the user to grant any required permission in macOS. For a whole-display screenshot, run `offstage screenshot -o FILE` and skip window selection.
2. Find the target with `offstage windows` or `offstage wait APP --timeout SECONDS`. Prefer a window that is already open. If one needs to be launched and uninterrupted desktop use matters, ask the user to open it first, since launching may take focus. If several windows fit the request, ask which one to use.
3. Keep the target's window ID and PID. If it is on a physical display, run `offstage place --window ID` and confirm the returned window's `displayID` matches `status.display.id`. Record whether you moved it. Use `offstage screenshot --window ID -o FILE` to capture just that window.

## Register each GUI call

1. Run `offstage handoff begin --window ID` before each GUI call, including a state read. Save `operation`. Check that `windows[0]` matches the intended ID, PID, and virtual display. Confirm that the GUI tool addresses that same window. If the tool targets only an app, proceed only when you can identify its target window unambiguously.
2. Make one GUI call. Use the first registration to read fresh state. If `handoffRevision` changes between registrations, discard the old GUI state and use this registration for a fresh read. After an input timeout, read the resulting state before deciding whether to repeat the input.
3. End every successful registration with `offstage handoff end --window ID --operation TOKEN`, even if target verification or the GUI call fails.

## Handle interruptions and finish

- If the user asks to take over, request `offstage handoff take --window ID`. On `handoff_paused`, `operation_mismatch`, or a reply with `waiting` or `taken`, inspect the target's handoff in `offstage windows`. Pause while the user is taking or holding the window. Let the user choose when to resume. Before continuing, confirm the same ID and PID are back on the virtual display and start with a registered state read.
- If the window is busy, blocked, missing, outside the virtual display, or the GUI tool's target remains ambiguous, stop operating it. Report the specific problem and share the most recent relevant screenshot if available.
- On completion, return windows you moved with `offstage release --window ID` unless the user asked to keep them there. Leave pre-positioned windows in place unless the user asks for their return. Report where the released window landed and link to any requested artifacts.
