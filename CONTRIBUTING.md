# Contributing to Comux

Bug reports and pull requests are welcome. Open an issue before a large change.
Report a security problem privately: see [SECURITY.md](SECURITY.md).

## Build

You need macOS 15 or later, Xcode with Swift 6.2 or later and
[Tuist](https://tuist.dev). No certificate: the build is signed ad hoc.

```bash
brew install tuist gitleaks
scripts/gate-xcode27.sh --build   # fetches dependencies, generates the project, builds
open Comux.xcworkspace            # run the Comux scheme (Cmd+R)
```

## Test

This repository runs no hosted CI. Run the checks on your Mac and say in the pull
request what you ran.

```bash
scripts/gate-xcode27.sh                                      # the whole test suite
scripts/gate-xcode27.sh -only-testing:DomainTests/SomeTests  # one suite, by type name
scripts/secret-scan.sh                                       # origin/main..HEAD
scripts/secret-scan.sh --worktree                            # uncommitted changes
scripts/tests/test_release.sh                                # the release script
```

`scripts/install-git-hooks.sh` installs a pre-push hook that runs the secret scan.

## Code

| Folder | Content |
|---|---|
| `Sources/Domain` | models, `QuotaMonitor`, repository protocols |
| `Sources/Infrastructure` | probes, storage, adapters |
| `Sources/App` | SwiftUI views and composition |

Views read the domain directly; there is no view model layer. Put dependencies
behind `@Mockable` protocols and test state, not method calls. The
[architecture notes](docs/architecture/ARCHITECTURE.md) have the details.

A new provider goes in this order: parsing tests, probe tests, probe,
registration. `AntigravityUsageProbe` is a good reference. A provider must work
with what a user has on their own Mac, with no private service.

## Pull requests

- One topic per pull request, with tests.
- Commit messages: simple present, factual (`Add the weekly window to Grok`).
- Everything visible in the app is in English.
- No credential, personal path or private host name in code, tests or pictures.
  Screenshots use invented data.
- A dependency change updates the licence texts: run
  `python3 scripts/collect-licenses.py` and update
  [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

Contributions are under the [MIT licence](LICENSE).

## Release (maintainer)

A release is built and published from a Mac that holds a Developer ID certificate
and a `notarytool` keychain profile. It also needs `create-dmg`, `gitleaks`, `gh`
and a denylist of terms that must not ship (one regular expression per line, kept
outside the repository, by default `~/.config/comux/publish-denylist`). Write the
`CHANGELOG.md` section for the version first.

```bash
brew install create-dmg gitleaks gh
export COMUX_TEAM_ID=<team id> COMUX_NOTARY_PROFILE=<profile name>

scripts/release.sh --version 1.0.0             # dry run: checks and plan
scripts/release.sh --version 1.0.0 --execute   # universal build, signature, notarization, DMG, cask
# install the DMG from build/release-1.0.0 and try it
scripts/release.sh --version 1.0.0 --publish   # GitHub release and Homebrew tap
```

`--publish` needs the build, the checkout and `origin/main` to be the same commit.
`scripts/release.sh --help` lists the options.
