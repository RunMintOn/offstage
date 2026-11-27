# offstage

给 macOS 多出一块看不见的显示器。Agent 的窗口住在那里，你的屏幕、光标和前台应用不受影响。

v1 的完整设计记录在 `.scratch/offstage-v1/spec.md`。改设计先改那份文件。
继续开发前读 `docs/status.md`，里面记录了当前实现、可复跑的验收和安装版更新方式。
App 改动验证通过后，按 `docs/status.md` 的方式用原签名更新 `~/Applications/offstage.app`，并确认安装版能正常启用。先通过正常停用流程取回窗口并结束录屏。
系统 API 约束、Swift/SPM 坑位和未验证项在 `docs/implementation-notes.md`。
显示器摆位、光标误入和对应验收在 `docs/pointer-layout.md`。
用 `37-cua-mcp` 操作 App 时若遇到 `-10005: timeoutReached`，先读 `docs/computer-use-integration.md`。

## Agent skills

### Issue tracker

Issues live as markdown files under `.scratch/<feature-slug>/` in this repo. See `docs/agents/issue-tracker.md`.

### Triage labels

The five canonical triage roles, each label string equal to its role name. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
