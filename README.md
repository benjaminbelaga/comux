# Comux

Comux is a free, open-source macOS menu bar app that shows the quota left on
Claude Code, Codex, Gemini and your other AI coding plans, for each account, and
when it resets.

```bash
brew install benjaminbelaga/tap/comux
```

Or [download the DMG](https://github.com/benjaminbelaga/comux/releases/latest/download/Comux.dmg),
open it and drag Comux to Applications. macOS 15 or later.
Website: [comux.app](https://comux.app).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/img/hero-dark.webp">
  <img src="docs/assets/img/hero-light.webp" alt="Comux showing the quota left on several accounts">
</picture>

## Features

- **Every quota in the menu bar**: session, weekly and monthly windows, with reset times.
- **Several accounts** for Claude, Codex, OpenCode Go, Command Code and Ollama Cloud,
  each reading shown under its own login.
- **Which account to use first**, and a calendar of the next seven days of resets.
- **Notifications** when a quota turns low.
- **Notch and Touch Bar**: follow a Claude Code session and your gauges at a glance.
- **Daily Claude cost**, estimated from your local session logs, when Overview Mode is
  off in Settings.
- **Themes**, including your own `.itermcolors` files, and a resizable window.
- **Scriptable**: a status file, `comux://` links and your own
  [provider scripts](docs/features/extensions.md).
- **On your iPhone**, if you turn it on, through [Notify!](docs/features/notify.md).

A quota is *healthy* above 50 % left, a *warning* from 20 to 50 %, *critical*
under 20 % and *depleted* at 0 %.

## Providers

Comux reads each provider with the login, tool or key you already have. On first
launch it follows the tools it finds on your Mac; add the others with **+**.

| Provider | What Comux needs |
|---|---|
| Claude | `claude`, signed in |
| Codex | `codex login` |
| Alibaba Token Plan | the `bl` CLI, an API key or a browser cookie |
| Gemini | `gemini` CLI, signed in |
| Antigravity | Antigravity, signed in |
| GitHub Copilot | a GitHub token, entered in Settings |
| OpenCode Go | its local database or an API key |
| Command Code | `cmd login` or an API key |
| Ollama Cloud | an API key |
| Amp Code | the `amp` CLI |
| Kiro | `kiro-cli`, signed in |
| Cursor | Cursor, signed in |
| DeepSeek | an API key |
| Vercel AI Gateway | an API key |
| Mistral | Vibe session logs (an estimate, not a quota) |
| Oh My Pi | the `omp` CLI |
| Grok | the Grok CLI, signed in |

Kimi (the `kimi-auth` value of kimi.com, pasted in Settings, or `KIMI_AUTH_TOKEN`) and
Z.ai (Claude Code configured with a Z.ai endpoint) are under **+** too. Their readers
pass the unit tests but have not been tried with a live account: tell us how it goes.

## Several accounts

Claude, Codex, OpenCode Go, Command Code and Ollama Cloud take more than one account.
Add work, personal or client logins in **Settings > Providers**. Each keeps its own
limits and reset times. Choosing which account Comux shows does not change the
login your terminal uses. A Claude Code login added this way is read from its own
directory, set with `CLAUDE_CONFIG_DIR`, and a Codex login from its own home, set with `CODEX_HOME`.

## Update

```bash
brew upgrade comux
```

If you installed from the DMG, download the next one and replace the app. Comux
does not update itself.

## Build from source

You need Xcode with Swift 6.2 or later and [Tuist](https://tuist.dev). No
certificate: the build is signed ad hoc.

```bash
git clone https://github.com/benjaminbelaga/comux.git
cd comux
brew install tuist
scripts/gate-xcode27.sh --build   # fetches dependencies, generates the project, builds
open Comux.xcworkspace            # run the Comux scheme (Cmd+R)
```

[CONTRIBUTING.md](CONTRIBUTING.md) has the tests and the release steps.

## Privacy

- No Comux account, no Comux server, no analytics, no telemetry.
- To read a quota, Comux uses the logins your tools keep on your Mac and talks to
  the providers' own services. It may read their local files, Keychain items and,
  if you choose that method for Alibaba, a browser cookie.
- API keys you enter for providers are stored in the macOS Keychain.
- The notch session view adds hooks to Claude Code's settings and listens on your
  Mac only. It is yours to switch on.
- Notify! is off until you set it up. It then receives provider names, quota
  labels and percentages.
- Provider scripts you add run with your user rights. Read them first.

## Credits

Comux started from [ClaudeBar](https://github.com/tddworks/ClaudeBar) by TDDWorks
and its [contributors](https://github.com/tddworks/ClaudeBar/graphs/contributors).
Thank you. Comux is independent, not affiliated with or endorsed by TDDWorks, and
unrelated to the `comux` package on npm.

## Licence

[MIT](LICENSE). See [NOTICE.md](NOTICE.md) and
[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). Provider names and logos belong
to their owners.
