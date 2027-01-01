# Comux

Open-source macOS menu bar app that shows how much quota is left on your AI coding
subscriptions, for people with several of them and several accounts of each.
Website: <https://comux.app>.

> **State of this repository.** There is no release, download or Homebrew cask yet.
> The code here is an earlier snapshot of Comux in which the app and its targets are
> still named **Cortex**, the working name (bundle id `fr.yoyaku.cortex`, URL scheme
> `cortex://`). An up-to-date build is being prepared.
>
> **Built on ClaudeBar.** Comux is derived from
> [ClaudeBar](https://github.com/tddworks/ClaudeBar) by TDDWorks and its contributors.
> It started from their MIT-licensed code (September 2026); ClaudeBar is now
> Apache-2.0. Comux is independent, not affiliated with or endorsed by TDDWorks
> (see [`NOTICE.md`](NOTICE.md)). It is also unrelated to the `comux` package on npm.
>
> **Coming from ClaudeBar.** On first launch the app copies the Keychain items and
> preferences it needs from `com.tddworks.claudebar` into its own namespace and leaves
> the old ones untouched. macOS treats it as a different app, so permission prompts
> come back once.

[![Swift 6.2](https://img.shields.io/badge/Swift-6.2-orange.svg)](https://swift.org)
[![Platform](https://img.shields.io/badge/Platform-macOS%2015-blue.svg)](https://developer.apple.com)

Comux reads Claude, Codex, Gemini, GitHub Copilot, Antigravity, Cursor, AWS Kiro, DeepSeek, Mistral, Amp Code, OpenCode Go, Command Code, Ollama Cloud, Oh My Pi, Grok, Vercel AI Gateway and Alibaba Token Plan directly. Kimi, Z.ai, MiniMax and AWS Bedrock currently need llm-router, a separate tool that is not public.

Featuring full **MacBook Touch Bar integration** with persistent, centered multi-provider quota gauges, **MacBook Notch Live Activity**, **Multi-Account Switching**, and Raycast-style **User Extensions**.

### Multi-Account Switching & Multi-Window Quotas

Comux supports seamless **Multi-Account Switching** for providers that support multiple logins (e.g. personal, work, client accounts). Configure multiple accounts in **Settings > Providers**, and switch between them from the account catalogue or provider row menu.

Each provider displays separate progress bars for multiple quota windows—for example, tracking your **5-hour session quota** and **7-day weekly quota** simultaneously with dedicated countdown timers.

---

## Quota Thresholds & Color Coding

Every quota is tracked in real time and color-coded based on remaining capacity:

| Remaining | Status | Color | Description |
|-----------|--------|-------|-------------|
| > 50% | Healthy | Blue / Green | Ample quota available |
| 20-50% | Warning | Yellow / Amber | Approaching usage threshold or accelerated burn rate |
| < 20% | Critical | Red | Low quota remaining; alerts triggered |
| 0% | Depleted | Gray | Quota exhausted |

## Features

- **Multi-Provider Support** - The providers listed above, in one place
- **Provider Enable/Disable** - Toggle individual providers on/off from Settings to customize your monitoring
- **Real-Time Quota Tracking** - View Session, Weekly, and Model-specific usage percentages
- **Multiple Themes** - Light, Dark, CLI, Christmas, and [imported terminal themes](#import-terminal-theme) (.itermcolors)
- **Automatic Adaptation** - System theme follows your macOS appearance; Christmas auto-enables during the holiday season
- **Visual Status Indicators** - Color-coded progress bars (green/yellow/red) show quota health
- **System Notifications** - Get alerted when quota status changes to warning or critical
- **Touch Bar Integration** - Persistent MacBook Touch Bar widget with real-time multi-provider gauges, progress bars, and an interactive pixel mascot ([learn more](#touch-bar-integration))
- **Notify! iPhone Publishing** - Push quota state to your iPhone via [Notify!](https://getnotifyapp.com) on three surfaces: a Lock Screen Live Activity showing up to six quota windows, a Home Screen widget carrying that same content but staying put, and a Lock Screen widget gauge for one chosen quota (off by default, see below)
- **Auto-Refresh** - Automatically updates quotas at configurable intervals
- **Keyboard Shortcuts** - Quick access with `⌘D` (Dashboard) and `⌘R` (Refresh)

> [!TIP]
> You can also enable **Burn Rate Warnings** in **Settings > General** to trigger alerts based on your real-time consumption velocity against remaining time rather than fixed percentage cutoffs.

## Touch Bar Integration

Comux features native, system-wide Touch Bar integration for MacBook Pro models equipped with an Apple Touch Bar (including M1/M2 and Intel). This runs 100% natively inside Comux—requiring **no third-party app** (no BetterTouchTool or MTMR required) and **no special accessibility permissions**.

### Key Touch Bar Features

- **Always Visible System-Wide (`placement: 0`)**: Uses macOS system-modal function bar presentation. The widget remains persistently visible across all full-screen windows and apps, automatically re-asserting on app switching and system unlock while keeping your system Escape key and Control Strip media/volume controls intact.
- **Centered, Clean Multi-Provider Quota Gauges**:
  - Balanced, centered layout across the Touch Bar for single or multi-provider views.
  - Displays authentic provider logos (Claude, Gemini, Antigravity, GitHub Copilot, Codex, etc.).
  - Multi-segment provider views matching your menu bar configuration (e.g. `[Logo] Gemini 40% | [Logo] Claude 0%`).
  - High-precision bold monospaced percentage readout with warning indicator (`!`) when quota is critical (≥ 90%).
  - Sleek rounded progress bars with 100% track reference and adaptive color coding (healthy blue, warning amber, critical red).
  - Reset countdown timer (e.g., `2:15`, `35m`, `3d`).
- **Battery-Friendly & Ultra Lightweight**: Redraws only when quota state updates; consumes 0% idle CPU and zero background animation overhead.
- **One-Tap Access**: Tap anywhere on the quota gauges on the Touch Bar to instantly summon the full Comux dropdown popover (`cortex://open`).

> [!TIP]
> For detailed architecture, Touch Bar configuration, and customization details, see the [Full Touch Bar Guide](docs/touchbar/TOUCHBAR_GUIDE.md).


## MacBook Notch Live Activity

Comux can render Claude Code's session and quota state directly in your MacBook notch (Settings > General > Notch Live Activity):

- **Idle Mode**: Displays your selected provider's most depleted quota at a glance.
- **Active Session Mode**: Displays repository name, elapsed time, and the number of active subagents fanned out.
- **Permission Alert**: Prominently highlights when Claude Code is waiting for permission in terminal.
- **Hover Popover**: Hovering expands the notch into a full status view with active session list, quota cards, and quick action buttons.
- **Virtual Notch**: Displays without a physical notch (or external monitors) automatically receive an elegant virtual notch sized to the menu bar.

> [!NOTE]
> Read the complete documentation at [docs/features/notch-live-activity.md](docs/features/notch-live-activity.md).

## Requirements

- macOS 15+
- Swift 6.2+
- Providers and CLI tools you wish to monitor:
  - [Claude](https://claude.ai/code) - CLI mode (`claude`) or direct OAuth API mode
  - [Codex](https://github.com/openai/codex) - CLI RPC mode (`codex`) or ChatGPT backend API mode
  - [Gemini](https://github.com/google-gemini/gemini-cli) - `gemini` CLI
  - [GitHub Copilot](https://github.com/features/copilot) - Billing API or Internal Copilot API mode
  - [Antigravity](https://antigravity.google) - Auto-detected when running locally
  - [Cursor](https://cursor.com) - Auto-detected via local SQLite DB and usage API
  - [AWS Bedrock](https://aws.amazon.com/bedrock/) - AWS SSO profile or IAM credentials
  - [AWS Kiro](https://kiro.dev) - `kiro-cli` via `uv tool install kiro-cli`
  - [Kimi](https://www.kimi.com/code/console) - `kimi` CLI mode (recommended) or API cookie mode
  - [DeepSeek](https://www.deepseek.com) - API key configured in Settings
  - [Mistral](https://mistral.ai) - Backed by Vibe session logs
  - [MiniMax](https://www.minimax.io) - Coding Plan API key (International / China)
  - [Alibaba Coding Plan](https://bailian.console.aliyun.com) - Model Studio API key or browser cookie
  - [Z.ai](https://z.ai/subscribe) - Configure Claude Code with GLM Coding Plan endpoint
  - [Amp Code](https://ampcode.com) - Auto-detected when `amp` CLI is installed
  - [OpenCode Go](https://opencode.ai/go) - Local SQLite DB or Zen API key
  - [Oh My Pi](https://omp.sh) - Aggregates account usage via `omp usage --json`
  - [Grok Build](https://docs.x.ai) - Tracks xAI credits using CLI OAuth credentials
  - [Command Code](https://commandcode.ai) - Tracks 5-hour, weekly, and monthly credit windows from the same API the `cmd` CLI uses
  - [Vercel](https://vercel.com) - Token-based quota tracking
  - [Custom Extensions](docs/features/extensions.md) - Drop custom scripts into `~/.claudebar/extensions/`

### Provider Setup Guides

<details>
<summary><strong>Kimi Setup</strong></summary>

Kimi supports two probe modes, configurable in **Settings > Kimi Configuration**:
- **CLI Mode (Recommended)**: Launches interactive `kimi` and executes `/usage`. Requires `uv tool install kimi-cli` or `pip install kimi-cli`. No Full Disk Access required.
- **API Mode**: Calls Kimi Connect-RPC directly using browser cookie auth. Requires **Full Disk Access** for Cortex in **System Settings > Privacy & Security > Full Disk Access** (or set `KIMI_AUTH_TOKEN`).
</details>

<details>
<summary><strong>AWS Kiro Setup</strong></summary>

Kiro monitors AWS Kiro (formerly CodeWhisperer) usage via `kiro-cli`.
- **Install**: `uv tool install kiro-cli` or `pip install kiro-cli`
- **Authenticate**: Run `kiro-cli` and complete the login prompt (or use Kiro IDE).
</details>

<details>
<summary><strong>AWS Bedrock Setup</strong></summary>

Monitors daily spend, token counts, and per-model breakdowns via CloudWatch.
- Configure AWS SSO profile or environment variables in **Settings > Bedrock**.
- Select target inference regions (e.g. `us-east-1`, `us-west-2`).
</details>

<details>
<summary><strong>Alibaba Coding Plan Setup</strong></summary>

Monitors 5-hour session, weekly, and monthly quotas on Alibaba Model Studio / Bailian.
- Choose region: International (`modelstudio.console.alibabacloud.com`) or China Mainland (`bailian.console.aliyun.com`).
- Authenticate via API key or browser cookie extraction.
</details>

<details>
<summary><strong>Cursor Setup</strong></summary>

Automatically detects your active Cursor IDE installation and reads authentication tokens from Cursor's local SQLite database. Displays included requests and on-demand spend.
</details>

## URL Schemes

Comux supports the `cortex://` URL scheme for quick actions from Raycast, Alfred, Touch Bar widgets, or terminal. The legacy `claudebar://` scheme remains registered for migrated installations:

| URL Scheme | Action | CLI Example |
|---|---|---|
| `cortex://open` | Toggles the Comux dropdown popover | `open cortex://open` |
| `cortex://refresh` | Triggers immediate quota refresh for all providers | `open cortex://refresh` |
| `cortex://settings` | Opens the Comux Settings window | `open cortex://settings` |

### Notify! Setup

Publishing quota state to your iPhone is optional and off by default. It is configured in **Settings > Notify!**.

1. Get [Notify!](https://getnotifyapp.com). It runs on Mac, on iOS, and on any device through web push.
2. **For the Live Activity, open Notify! once on the iPhone or iPad you are publishing to.** One cannot be started until that device has registered a push-to-start credential, and only opening the app produces one. Skip this step if you only want the widgets, which are polled rather than pushed, and skip it for a Mac or browser ID, which cannot show a Live Activity at all.
3. In Notify!, copy your device ID and device token.
4. Put them in the **Device ID** and **Token** fields in Comux's Notify! settings pane and press **Save Link**. Pasting a whole notification URL into the Device ID field works too, Comux splits it across both. **Verify Device** confirms the pair against Notify! and names the phone it belongs to. Then turn **Publish to Notify!** on.

The Live Activity needs an iPhone or iPad ID. Notify! also issues IDs for Macs and browsers, and those keep both widgets perfectly well, but Notify! cannot start a Live Activity on one, so Comux disables just that switch and says why. A group ID receives notifications but owns no Lock Screen or Home Screen of its own, so it gets none of the three.

All three surfaces can be turned off separately, and you can choose which quota the gauge shows. The Home Screen widget shows the same thing as the Live Activity, and the difference is that it stays: a Live Activity appears while something is happening and then goes away, while the Home Screen widget sits where you put it and always shows the latest state. It needs a recent Notify! app, where you turn it on under **Settings > Home Screen Widgets**, and you place it yourself through iOS's own widget picker. Notify! can also switch the surface off at its own end while it is still rolling out; Comux treats that as "not yet", pauses just that widget, and carries on publishing the other two.

Note that this sends provider names, quota window labels and remaining percentages to a third-party service. The device token is stored in the Keychain, not in `~/.claudebar/settings.json`. A build you compile yourself is ad-hoc signed and the Keychain refuses it, so on those the token falls back to Comux's app credentials and the pane says so.

Full details: [docs/features/notify.md](docs/features/notify.md).

## Installation

There is no signed release or Homebrew cask. Build from source with macOS 15+,
Xcode with Swift 6.2 and [Tuist](https://tuist.dev):

```bash
git clone https://github.com/benjaminbelaga/comux.git
cd comux
brew install tuist
tuist install
tuist generate
open Cortex.xcworkspace
```

Run from Xcode with the Debug configuration, which is set to ad-hoc signing. The
Release configuration expects the maintainer's Developer ID certificate. These
steps have not been verified on a clean Mac; please
[open an issue](https://github.com/benjaminbelaga/comux/issues) where they break.

## Usage

Press `Cmd+R` in Xcode. The app appears in your menu bar; click it to see the quota
of each provider.

### llm-router is optional

The maintainer runs a separate tool, `llm-router`, that serves shared quota
snapshots. It is not public. Two behaviors reflect that origin and stay inert without it:

- **Curated defaults**: niche native providers and pay-as-you-go connectors
  are hidden until explicitly enabled from the `+` catalogue. Nothing is
  ever deleted — re-enabling is one click.
- **Legacy alias binding** (`default`/`webmaster`/`tech` → router aliases):
  runs only when the precise pre-migration signature is detected
  (`integration.legacyAliasBinding`, default off for fresh installs).

A fresh install without llm-router gets native Claude/Codex rows via the
autonomous probes (see `RouterSourceModeMigration` for the exact
fresh-install defaults).

## Development

The project uses [Tuist](https://tuist.io) for dependency management and Xcode project generation.

### Quick Start

```bash
# Install Tuist (if not installed)
brew install tuist

# Install dependencies
tuist install

# Generate Xcode project and open
tuist generate
open Cortex.xcworkspace
```

### Build & Test

```bash
# Build the project
tuist build

# Run all tests
tuist test

# Run tests with coverage
tuist test --result-bundle-path TestResults.xcresult -- -enableCodeCoverage YES

# Build release configuration
tuist build Cortex -C Release
```

### Secret Scan (required before pushing)

Comux is a public repository: a credential that reaches `main` is leaked the
moment it lands. Every path to `main` therefore runs the same
[gitleaks](https://github.com/gitleaks/gitleaks) scan (`scripts/secret-scan.sh`,
rules in `.gitleaks.toml`): the publish script, the CI `secret-scan` job, and a
`pre-push` hook you install once per clone:

```bash
brew install gitleaks
scripts/install-git-hooks.sh        # installs .git/hooks/pre-push

scripts/secret-scan.sh              # scan origin/main..HEAD by hand
scripts/secret-scan.sh --worktree   # scan uncommitted changes
```

A finding aborts the push (output is redacted). Rotate the credential first,
then rewrite the commit — a rotated key is the only acceptable fix, never an
allowlist entry. Only literal test fixtures belong in `.gitleaks.toml`.

### SwiftUI Previews

After opening in Xcode, SwiftUI previews will work with `Cmd+Option+Return`. The project is configured with `ENABLE_DEBUG_DYLIB` for preview support.

## Architecture

> **Full documentation:** [docs/architecture/ARCHITECTURE.md](docs/architecture/ARCHITECTURE.md)

Comux uses a **layered architecture** with `QuotaMonitor` as the single source of truth:

| Layer | Purpose |
|-------|---------|
| **App** | SwiftUI views consuming domain directly (no ViewModel) |
| **Domain** | Rich models, `QuotaMonitor`, repository protocols |
| **Infrastructure** | Probes, storage implementations, adapters, drivers |

### Key Design Decisions

- **Single Source of Truth** - `QuotaMonitor` owns all provider state
- **Repository Pattern** - Settings and credentials abstracted behind injectable protocols (`JSONSettingsRepository`)
- **Protocol-Based DI** - `@Mockable` protocols enable testability
- **Chicago School TDD** - Tests verify state changes, not method calls
- **No ViewModel/AppState** - Views consume domain directly

## Import Terminal Theme

Match Comux's appearance to your terminal. Import any `.itermcolors` file:

1. Open **Settings** (gear icon)
2. Click **Import .itermcolors**
3. Select your file (export from iTerm2: Preferences > Profiles > Colors > Color Presets > Export)

450+ pre-made schemes available at [iTerm2-Color-Schemes](https://github.com/mbadolato/iTerm2-Color-Schemes/tree/master/schemes).

Imported themes are saved in `~/.claudebar/themes/` and persist across restarts.

## User Extensions

Create your own provider monitoring modules by dropping a manifest and script into `~/.claudebar/extensions/`. Extensions can define quota grids, daily usage cards, and automated HTTP health checks.

See [docs/features/extensions.md](docs/features/extensions.md) for full specification and example implementations.

## Contributing

[Open an issue](https://github.com/benjaminbelaga/comux/issues) before a large change.
A new provider follows the order parsing tests, probe tests, implementation,
registration; `AntigravityUsageProbe` is a good reference.

## Dependencies

- [Sparkle](https://sparkle-project.org/) - Auto-update framework
- [Mockable](https://github.com/Kolos65/Mockable) - Protocol mocking for tests
- [Tuist](https://tuist.io) - Xcode project generation (for SwiftUI previews)

## Releasing

No public release has been published. The release workflow and its requirements are
in [the release workflow](.github/workflows/release.yml).

## Credits

Comux is built on [ClaudeBar](https://github.com/tddworks/ClaudeBar). Thank you to
TDDWorks and the [ClaudeBar contributors](https://github.com/tddworks/ClaudeBar/graphs/contributors).

## Multiple Providers in the Menu Bar

In **Settings → Menu Bar**, enable percentage or duration display and select up
to three providers. Each selected provider has its own card for choosing a quota,
an optional secondary quota, and stacked text size. Their existing logos identify
the readouts, while tooltips retain provider names. All displayed providers refresh
in the background. Choices are preserved when a provider is removed and added again,
and existing single-provider settings are retained. Providers awaiting data show `—`.

## License

MIT, see [`LICENSE`](LICENSE), [`NOTICE.md`](NOTICE.md) and
[`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md).
