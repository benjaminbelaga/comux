import json, pathlib
D = pathlib.Path(__file__).resolve().parent.parent.parent / 'docs'
G='https://github.com/benjaminbelaga/comux'
DMG=G+'/releases/latest/download/Comux.dmg'
CMD='brew install benjaminbelaga/tap/comux'
TITLE='Comux: Claude, Codex and Gemini quotas in your Mac menu bar'
DESC='Free, open-source macOS menu bar app. See the 5-hour and weekly limits left on Claude Code, Codex, Gemini, Copilot and 13 more, for each account, and when they reset.'
LEAD='Comux is a free macOS menu bar app that shows the quota left on Claude Code, Codex, Gemini and your other AI coding plans, for each account, and when it resets.'
LD=json.dumps({"@context":"https://schema.org","@graph":[
 {"@type":"WebSite","name":"Comux","alternateName":"comux.app","url":"https://comux.app/"},
 {"@type":"SoftwareApplication","name":"Comux","url":"https://comux.app/","applicationCategory":"DeveloperApplication","operatingSystem":"macOS 15 or later","description":LEAD,"offers":{"@type":"Offer","price":"0","priceCurrency":"USD"},"downloadUrl":DMG,"softwareVersion":"1.0.0","license":G+'/blob/main/LICENSE',"sameAs":G,"author":{"@type":"Person","name":"Benjamin Belaga"}},
]}, ensure_ascii=False)

def install(idn):
    return f'''<div class="brew"><code><span aria-hidden="true">$ </span><span id="{idn}">brew install <wbr>benjaminbelaga/tap/comux</span></code><button type="button" class="copy" data-copy="{idn}" hidden>Copy</button></div>
<div class="actions"><a class="btn" href="{DMG}">Download the .dmg</a><a class="btn ghost" href="{G}">View the source</a></div>'''

def pair(name,w,h,alt,cls='',lazy=True):
    l=' loading="lazy"' if lazy else ' fetchpriority="high"'
    return f'''<picture class="shot {cls}"><source media="(prefers-color-scheme: light)" srcset="assets/img/{name}-light.webp"><img src="assets/img/{name}-dark.webp" width="{w}" height="{h}" alt="{alt}"{l}></picture>'''

providers=[('claude','Claude','CLI or OAuth'),('codex','Codex','CLI or API'),('qwen','Alibaba Token Plan','bl CLI or key'),('gemini','Gemini','CLI sign-in'),('antigravity','Antigravity','local app'),('copilot','GitHub Copilot','GitHub API'),('opencode','OpenCode Go','local data or key'),('commandcode','Command Code','API key'),('ollama','Ollama Cloud','API key'),('amp','Amp Code','amp CLI'),('kiro','Kiro','kiro-cli'),('cursor','Cursor','local database'),('deepseek','DeepSeek','API key'),('vercel','Vercel AI Gateway','API key'),('mistral','Mistral','local logs'),('omp','Oh My Pi','omp CLI'),('grok','Grok','CLI sign-in')]
def logo(k):
    img=lambda f:f'<img src="assets/img/providers/{f}.webp" width="44" height="44" alt="" loading="lazy">'
    if k=='opencode': return '<picture><source media="(prefers-color-scheme: light)" srcset="assets/img/providers/opencode-light.webp">'+img('opencode-dark')+'</picture>'
    return img(k)
tiles=''.join(f'<li>{logo(k)}<span><strong>{n}</strong><small>{h}</small></span></li>\n' for k,n,h in providers)

def cls(v): return 'crit' if v<20 else 'warn' if v<50 else 'ok'
def meter(l,v): return f'<span class="m {cls(v)}"><span class="m-bar" aria-hidden="true"><i style="--v:{v}%"></i></span><span class="m-val">{v}%</span><span class="m-name">{l}</span></span>'
accts=[('Claude','Personal',82,64,'3:40'),('Claude','Work',18,62,'1:12'),('Claude','Client',96,91,'4:55'),('Codex','Personal',74,48,'2:05'),('Codex','Work',41,9,'3:18')]
cols=''
for p,a,s,w,r in accts:
    h,m=map(int,r.split(':'))
    cols+=f'<li><span class="who"><small>{p}</small><strong>{a}</strong></span><span class="pair">{meter("5h",s)}{meter("week",w)}</span><span class="reset">resets in <time data-minutes="{h*60+m}">{h}h {m:02d}m</time></span></li>\n'

themes=[('light','Light'),('dark','Dark'),('cli','CLI'),('slate','Slate'),('christmas','Christmas')]
radios=''.join(f'<input type="radio" name="theme" id="t-{k}"{" checked" if k=="dark" else ""}><label for="t-{k}">{n}</label>' for k,n in themes)
timgs=''.join(f'<img class="shot th-{k}" src="assets/img/theme-{k}.webp" width="1040" height="{dict(light=944,dark=944,cli=1000,slate=936,christmas=944)[k]}" alt="The Comux menu in the {n} theme, with example accounts." loading="lazy">\n' for k,n in themes)

def icon(p): return f'<svg viewBox="0 0 24 24" aria-hidden="true">{p}</svg>'
features=[
('<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M3 9h18M13 7h1M17 7h1"/>','In your menu bar','Up to three providers, as a percentage or the time left.'),
('<path d="M3 5h18v14H3zM8 5v3a2 2 0 0 0 2 2h4a2 2 0 0 0 2-2V5"/>','Notch','Follow your Claude Code session at the top of the screen.'),
('<rect x="2" y="8" width="20" height="8" rx="2"/><path d="M6 12h2M11 12h2M16 12h2"/>','Touch Bar','Keep your gauges in view on a MacBook that has one.'),
('<path d="M6 16V11a6 6 0 0 1 12 0v5l2 2H4zM10 21h4"/>','Notifications','Know when a quota turns low, before a task stops on it.'),
('<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M3 8h18M14 20l6-6"/>','Resizable window','Open the same view beside the menu, as large as you like.'),
('<path d="M9 8l-5 4 5 4M15 8l5 4-5 4"/>','Scriptable','A status file for your own tools, and providers you add by script.'),
]
cards=''.join(f'<li class="rv">{icon(i)}<h3>{t}</h3><p>{d}</p></li>\n' for i,t,d in features)

questions=[
('Can I see my Claude Code and Codex usage in the Mac menu bar?','Yes. Click the Comux icon: every account shows the 5-hour and weekly limits it has left, and the time until they reset. Gemini, Copilot and 13 more plans sit in the same panel.'),
('Which Claude or Codex account should I use first?','Usually the one whose week resets soonest, because what is left at the reset is lost. Comux says which one, and passes over an account that is nearly out. It advises; it does not switch your login.'),
('Can I follow several Claude Code or Codex accounts at once?','Yes. Add each login in Settings, under Providers. Each one gets its own line, with its own usage, limits and reset time.'),
('When does my weekly limit reset?','Type /usage in Claude Code, or /status in Codex, for the account you are signed in to. Each account has its own day and hour, so Comux puts the resets of all of them for the next seven days in one calendar.'),
('Does Comux send my data anywhere?','There is no Comux account, server or telemetry. The app uses the logins and keys on your Mac and asks each provider for its own figures. The optional iPhone notifications are off until you set them up.'),
("Is this the only app called Comux?",'No. This one is the open-source quota app at comux.app, by Benjamin Belaga, started from ClaudeBar’s code. It is not Comux UK (television), cmux (a terminal) or the Codex menu bar app of the same name.'),
]
qa=''.join(f'<div class="rv alt"><dt>{q}</dt><dd>{a}</dd></div>\n' if i%2 else f'<div class="rv"><dt>{q}</dt><dd>{a}</dd></div>\n' for i,(q,a) in enumerate(questions))

html=f'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src 'self'; style-src 'self' 'unsafe-inline'; font-src 'self'; script-src 'self'; base-uri 'none'; form-action 'none'">
<title>{TITLE}</title>
<meta name="description" content="{DESC}">
<link rel="canonical" href="https://comux.app/">
<meta name="color-scheme" content="light dark">
<meta name="theme-color" content="#11191B" media="(prefers-color-scheme: dark)">
<meta name="theme-color" content="#F1F4F2" media="(prefers-color-scheme: light)">
<meta property="og:type" content="website">
<meta property="og:url" content="https://comux.app/">
<meta property="og:site_name" content="Comux">
<meta property="og:title" content="{TITLE}">
<meta property="og:description" content="{DESC}">
<meta property="og:image" content="https://comux.app/assets/img/og.png">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:image:alt" content="Comux: see what’s left on every account, beside the app’s menu with example accounts.">
<meta name="twitter:card" content="summary_large_image">
<script type="application/ld+json">{LD}</script>
<link rel="icon" href="/favicon.ico" sizes="48x48">
<link rel="icon" type="image/png" sizes="192x192" href="/assets/img/favicon-192.png">
<link rel="apple-touch-icon" href="assets/img/apple-touch-icon.png">
<link rel="preload" href="assets/fonts/archivo.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="assets/site.css">
<script src="assets/site.js" defer></script>
</head>
<body>
<a class="skip" href="#main">Skip to content</a>
<header><div class="wrap bar">
<a class="brand" href="#main"><img src="assets/img/icon-128.png" width="28" height="28" alt="">Comux</a>
<nav aria-label="Sections"><a href="#providers">Providers</a><a href="#accounts">Accounts</a><a href="#themes">Themes</a><a href="#features">Features</a><a href="{G}">GitHub</a></nav>
<a class="btn small" href="#get">Get Comux</a>
</div></header>
<main id="main" tabindex="-1">

<div class="hero wrap">
<div class="intro">
<p class="eyebrow">Free and open source · macOS menu bar</p>
<h1>See what’s left. <span>On every account.</span></h1>
<p class="sub">{LEAD}</p>
{install("cmd-top")}
<p class="fine">macOS 15 or later · No Comux account · MIT licence</p>
</div>
{pair("hero",1040,944,"The Comux menu with example accounts: Codex, then three Claude accounts with their 5-hour and weekly quota left, OpenCode Go and Gemini, with the account to use first.","hero-shot",False)}
</div>

<div class="wrap"><ul class="figures">
<li><b>17</b><span>providers read directly</span></li>
<li><b>6</b><span>built-in themes</span></li>
<li><b>3</b><span>providers in your menu bar</span></li>
<li><b>MIT</b><span>open source</span></li>
</ul></div>

<section id="providers" class="alt" aria-labelledby="providers-h"><div class="wrap">
<div class="head rv"><h2 id="providers-h">17 providers, read from your Mac.</h2>
<p>Comux uses the tools, files and keys you already have.</p></div>
<ul class="tiles rv">
{tiles}</ul>
<p class="foot">Need another one? <a href="{G}/blob/main/docs/features/extensions.md">Add it with a script.</a></p>
</div></section>

<section id="accounts" aria-labelledby="accounts-h"><div class="wrap">
<div class="head rv"><h2 id="accounts-h">Work, personal, client.<br>Each on its own line.</h2>
<p>Several accounts for Claude, Codex, OpenCode Go, Command Code and Ollama Cloud.</p></div>
<figure class="meters rv">
<ul aria-label="Quota left on five example accounts">
{cols}</ul>
<figcaption><span class="key ok">50% or more</span><span class="key warn">20 to 49%</span><span class="key crit">under 20%</span><span>Example figures</span></figcaption>
</figure>
<div class="split">
{pair("accounts",1240,894,"Comux with three Claude and two Codex example accounts unfolded, each with its own quota and reset time.","rv")}
<dl>
<div class="rv"><dt>Separate logins</dt><dd>Each reading is shown under the account it came from.</dd></div>
<div class="rv"><dt>Which one first</dt><dd>Comux points to the account to use first, so quota is not lost at reset.</dd></div>
<div class="rv"><dt>Every window</dt><dd>5-hour, weekly and monthly, where the provider reports them.</dd></div>
</dl>
</div>
</div></section>

<section id="calendar" class="alt" aria-labelledby="calendar-h"><div class="wrap">
<div class="head rv"><h2 id="calendar-h">Know when each one comes back.</h2>
<p>Seven days of resets across your accounts, in one calendar.</p></div>
{pair("calendar",1240,910,"A seven-day calendar showing when each example account resets.","wide rv")}
</div></section>

<section id="themes" aria-labelledby="themes-h"><div class="wrap">
<div class="head rv"><h2 id="themes-h">Make it look like your desk.</h2>
<p>Six built-in themes, including System, or your own iTerm2 colours.</p></div>
<fieldset class="themes"><legend class="vh">Theme shown</legend>
{radios}
<div class="stage">
{timgs}</div>
</fieldset>
</div></section>

<section id="features" class="alt" aria-labelledby="features-h"><div class="wrap">
<div class="head rv"><h2 id="features-h">Small app, useful details.</h2></div>
<ul class="cards">
{cards}</ul>
</div></section>

<section id="source" aria-labelledby="source-h"><div class="wrap">
<div class="head rv"><h2 id="source-h">Open source. Yours to check.</h2>
<p>Keys you add go into the macOS Keychain. This page has no tracking.</p></div>
<p class="links"><a href="{G}">Source</a><a href="{G}/blob/main/LICENSE">MIT licence</a><a href="{G}/blob/main/THIRD-PARTY-NOTICES.md">Third-party notices</a><a href="{G}/blob/main/CONTRIBUTING.md">Contribute</a><a href="{G}/blob/main/SECURITY.md">Security</a><a href="{G}/issues">Report a bug</a></p>
<p class="thanks">Comux started from <a href="https://github.com/tddworks/ClaudeBar">ClaudeBar</a> by TDDWorks and its contributors. Thank you.</p>
</div></section>

<section id="questions" aria-labelledby="questions-h"><div class="wrap">
<div class="head rv"><h2 id="questions-h">Questions</h2></div>
<dl class="qa">
{qa}</dl>
</div></section>

<section id="get" class="alt final" aria-labelledby="get-h"><div class="wrap">
<div class="head"><h2 id="get-h">One line to install.</h2></div>
{install("cmd-end")}
<p class="fine">macOS 15 or later · Free · Update with <code>brew upgrade</code> or the next .dmg</p>
</div></section>
</main>
<footer><div class="wrap">
<p><a href="{G}">GitHub</a> · <a href="{G}/releases">Releases</a> · <a href="{G}/issues">Issues</a> · <a href="{G}/blob/main/NOTICE.md">Notice</a> · Fonts: <a href="assets/fonts/OFL-Archivo.txt">Archivo</a>, <a href="assets/fonts/OFL-MartianMono.txt">Martian Mono</a></p>
<p>Independent project, not affiliated with the providers shown. Product names belong to their owners.</p>
</div></footer>
<p id="said" class="vh" role="status"></p>
</body>
</html>
'''
(D/'index.html').write_text(html)
