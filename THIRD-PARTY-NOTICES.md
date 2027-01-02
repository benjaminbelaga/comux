# Third-party notices: Comux

The full licence texts ship inside the app, in
`Comux.app/Contents/Resources/ThirdPartyLicenses.txt`, and in this repository in
[`Sources/App/Resources/ThirdPartyLicenses.txt`](Sources/App/Resources/ThirdPartyLicenses.txt).

The table lists every pin of `Tuist/Package.resolved`. Some are build or test
tools that do not end up in the app.

| Package | Source | License |
|---|---|---|
| apple/swift-argument-parser 1.8.2 | https://github.com/apple/swift-argument-parser | Apache-2.0 |
| swiftlang/swift-subprocess 1.0.0 | https://github.com/swiftlang/swift-subprocess | Apache-2.0 |
| swiftlang/swift-syntax 603.0.2 | https://github.com/swiftlang/swift-syntax | Apache-2.0 |
| apple/swift-system 1.8.1 | https://github.com/apple/swift-system | Apache-2.0 |
| orchetect/MenuBarExtraAccess 1.3.1 | https://github.com/orchetect/MenuBarExtraAccess | MIT |
| Kolos65/Mockable 0.6.4 | https://github.com/Kolos65/Mockable | MIT |
| steipete/SweetCookieKit 0.5.3 | https://github.com/steipete/SweetCookieKit | MIT |
| pointfreeco/xctest-dynamic-overlay 1.9.0 | https://github.com/pointfreeco/xctest-dynamic-overlay | MIT |
| sparkle-project/Sparkle 2.9.6 | https://github.com/sparkle-project/Sparkle | MIT |
| migueldeicaza/SwiftTerm 1.12.0 | https://github.com/migueldeicaza/SwiftTerm | MIT |

After a dependency change, run `tuist install`, then
`python3 scripts/collect-licenses.py`, and update the table above.

## Code and fonts included in this repository

### DynamicNotchKit

`Sources/App/Notch/NotchShape.swift` comes from
[DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit).

```
MIT License

Copyright (c) 2025 Kai Azim

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### IBM Plex Mono

The fonts in `Sources/App/Resources/Fonts/` are Copyright © 2017 IBM Corp. with
Reserved Font Name "Plex", under the SIL Open Font License 1.1. The full text is
in [`OFL-IBMPlex.txt`](Sources/App/Resources/Fonts/OFL-IBMPlex.txt).

## Names and logos

Provider names and logos belong to their owners. Comux shows them to name the
service a quota comes from, and is not affiliated with or endorsed by any of them.
