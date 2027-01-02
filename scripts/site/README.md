# Site generator and checks

`docs/` holds the comux.app site. Edit `build.py`, never `docs/index.html`.
## Build
    python3 scripts/site/build.py

## Check
    bash scripts/site/shoot-all.sh [CAPTURE_DIR]

Headless-Chrome captures of `docs/` at 1440, 1024 and 390 px; reports layout and console faults. Needs Node 22+ and Google Chrome. Captures and profiles go to `CAPTURE_DIR`, else a new folder under the system temp directory. `node scripts/site/og.js [DIR]` renders `og.png` there.

## Publish
    scripts/publish-site.sh [--dry-run]

Pushes `SITE` to `gh-pages` from `origin/main`, then tells IndexNow.
