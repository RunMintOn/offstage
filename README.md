<div align="center">
  <img src="docs/assets/offstage-icon.png" width="128" height="128" alt="">
  <h1>offstage</h1>
  <p><strong>Give your agent a virtual display while you keep using your Mac.</strong></p>
  <p>Move a window off your physical screen, watch or record it, and take it back when you want.</p>
  <p>English · <a href="README.zh-CN.md">简体中文</a></p>
  <p>
    <a href="#install">Install</a> ·
    <a href="#build-locally">Build locally</a> ·
    <a href="skills/offstage/">Agent Skill</a>
  </p>
</div>

## Install

Requires Apple Silicon and macOS 15 or later. An agent setup includes the **App, CLI, and offstage Skill**.

1. **Install the App and CLI.** With [Homebrew](https://brew.sh/) on your PATH, run:

   ```sh
   brew install --cask RunMintOn/offstage/offstage
   ```

   This installs `offstage.app` and puts `offstage` on your PATH. The [preview build](https://github.com/RunMintOn/offstage/releases/tag/v0.1.0) is not notarized by Apple. If macOS blocks the first launch, go to **System Settings → Privacy & Security → Open Anyway** after trying to open the app, then confirm. See [Apple’s instructions](https://support.apple.com/en-us/102445).
2. **Install the Skill.** Copy the [skills/offstage](skills/offstage/) directory into your agent’s Skills directory so it can load `offstage/SKILL.md`. Start a new agent session.
3. **Open the App and grant access.** Open `offstage` from Applications before running the CLI. Follow the macOS prompts for Accessibility and Screen Recording, then enable the virtual display. Run `offstage status` and look for `active: true`. If macOS still blocks the preview, [build locally](#build-locally).

For clicking and typing, the Skill can work with a Computer Use tool that can target the intended window.

### Move your first window

```sh
offstage status
offstage windows
offstage place --window ID
offstage screenshot --window ID -o /tmp/offstage.png
offstage release --window ID
```

Replace `ID` with a window ID from `offstage windows`. A manually installed copy in `~/Applications` also works via `"$HOME/Applications/offstage.app/Contents/MacOS/offstage" status`. If the CLI cannot connect, open the App first. Run `offstage --help` for the command list.

## Build locally

Use Swift 6 or later on a supported Mac. Clone `https://github.com/RunMintOn/offstage` and run these commands from the repository root. You can set `OFFSTAGE_SIGN_IDENTITY` to an existing signing identity before building.

```sh
app="$(bash scripts/build-app.sh)"
open "$app" --args --inactive --permissions
export PATH="$app/Contents/MacOS:$PATH"
offstage status
```

The PATH change above applies to the current shell. Grant both permissions in **Permissions & Appearance**, then run `offstage enable`. Reopen the panel from the menu or with `offstage permissions`. `offstage disable` returns managed windows before removing the virtual display.

Hover over the menu bar icon for a live thumbnail, or open **Floating Preview** to keep it visible. **Launch at Login** restores the display at your next login. Under **Virtual Display Position**, choose any outer corner of your physical display layout. The default is Top Left, and a new choice applies the next time you enable the display.

In **Permissions & Appearance**, pick an outline or solid menu bar icon and set the language for the App and Workbench. They follow the system by default and can be set to English or 简体中文. The CLI uses English.

## Hand a window to your agent

Choose **Send Front Window** to move the window you were using. **Return Window** waits for any registered agent operation to finish, then brings the window back. Choose **Resume Agent Work** when the agent can continue. The corresponding commands are `offstage handoff take --window ID` and `offstage handoff resume --window ID`.

If an agent has stopped and the window is still waiting to return, use **Force Return Window…**. When switching physical desktops during agent work, check `displaysHaveSeparateSpaces` in `offstage status`.

Open the target window before handing it to an agent if you need to keep working uninterrupted. On a cold start, some apps can appear on your physical screen and take focus.

## Record and review

Start and stop a recording from the menu bar or with `offstage record start` and `offstage record stop`. The CLI returns the saved MP4 path. Run `offstage mark "Save confirmation appeared"` to capture a key step. Marks made while recording include a video timestamp. `offstage recordings` lists the recent recordings and their steps.

Choose **Open Workbench** to view the live preview and recent recordings in a local browser tab. Select a recording and a key step to jump to that point and open its screenshot. `offstage workbench` returns the local URL. The Workbench remembers its port across restarts. If the port is taken, open the Workbench again to get a new address.

## Development

See the [project status](docs/status.md), [desktop acceptance checks](docs/desktop-acceptance.md), and [release guide](docs/release.md).

```sh
swift test
bash scripts/check-cli.sh
bash scripts/check-display.sh
bash scripts/dogfood.sh
bash scripts/check-workbench.sh
```

The desktop checks cover display lifecycle, targeted window movement, screenshots, and return. Use `bash scripts/dogfood.sh --reuse-display` with an already running, authorized copy. The Workbench check covers reconnection and replay in headless Chrome and requires `ffmpeg` and Playwright or `playwright-cli`.

## License

[MIT](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md) for the SpaceO code referenced by the virtual display bridge.
