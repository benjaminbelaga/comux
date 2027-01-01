# Third-party notices — Cortex

Generated from `Tuist/Package.resolved` (35 pins). License families below were
read from each checkout's `LICENSE*` file on 2026-09-20; full texts ship
inside the corresponding SwiftPM checkouts (re-fetchable via
`tuist install`), not vendored here.

| Package | Version | License |
|---|---|---|
| swift-server/async-http-client 1.36.0 | https://github.com/swift-server/async-http-client | Apache-2.0 |
| awslabs/aws-crt-swift 0.58.1 | https://github.com/awslabs/aws-crt-swift | Apache-2.0 |
| awslabs/aws-sdk-swift 1.6.99 | https://github.com/awslabs/aws-sdk-swift | Apache-2.0 |
| smithy-lang/smithy-swift 0.200.0 | https://github.com/smithy-lang/smithy-swift | Apache-2.0 |
| apple/swift-algorithms 1.2.1 | https://github.com/apple/swift-algorithms | Apache-2.0 |
| apple/swift-argument-parser 1.8.2 | https://github.com/apple/swift-argument-parser | Apache-2.0 |
| apple/swift-asn1 1.7.1 | https://github.com/apple/swift-asn1 | Apache-2.0 |
| apple/swift-async-algorithms 1.1.5 | https://github.com/apple/swift-async-algorithms | Apache-2.0 |
| apple/swift-atomics 1.3.1 | https://github.com/apple/swift-atomics | Apache-2.0 |
| apple/swift-certificates 1.19.4 | https://github.com/apple/swift-certificates | Apache-2.0 |
| apple/swift-collections 1.6.0 | https://github.com/apple/swift-collections | Apache-2.0 |
| apple/swift-configuration 1.2.0 | https://github.com/apple/swift-configuration | Apache-2.0 |
| apple/swift-crypto 4.5.1 | https://github.com/apple/swift-crypto | Apache-2.0 |
| apple/swift-distributed-tracing 1.4.1 | https://github.com/apple/swift-distributed-tracing | Apache-2.0 |
| apple/swift-http-structured-headers 1.7.0 | https://github.com/apple/swift-http-structured-headers | Apache-2.0 |
| apple/swift-http-types 1.6.0 | https://github.com/apple/swift-http-types | Apache-2.0 |
| apple/swift-log 1.15.0 | https://github.com/apple/swift-log | Apache-2.0 |
| apple/swift-nio 2.101.3 | https://github.com/apple/swift-nio | Apache-2.0 |
| apple/swift-nio-extras 1.34.3 | https://github.com/apple/swift-nio-extras | Apache-2.0 |
| apple/swift-nio-http2 1.45.0 | https://github.com/apple/swift-nio-http2 | Apache-2.0 |
| apple/swift-nio-ssl 2.37.2 | https://github.com/apple/swift-nio-ssl | Apache-2.0 |
| apple/swift-nio-transport-services 1.28.0 | https://github.com/apple/swift-nio-transport-services | Apache-2.0 |
| apple/swift-numerics 1.1.1 | https://github.com/apple/swift-numerics | Apache-2.0 |
| apple/swift-service-context 1.3.0 | https://github.com/apple/swift-service-context | Apache-2.0 |
| swift-server/swift-service-lifecycle 2.11.0 | https://github.com/swift-server/swift-service-lifecycle | Apache-2.0 |
| swiftlang/swift-subprocess 1.0.0 | https://github.com/swiftlang/swift-subprocess | Apache-2.0 |
| swiftlang/swift-syntax 603.0.2 | https://github.com/swiftlang/swift-syntax | Apache-2.0 |
| apple/swift-system 1.8.1 | https://github.com/apple/swift-system | Apache-2.0 |
| orchetect/MenuBarExtraAccess 1.3.1 | https://github.com/orchetect/MenuBarExtraAccess | MIT |
| Kolos65/Mockable 0.6.4 | https://github.com/Kolos65/Mockable | MIT |
| steipete/SweetCookieKit 0.5.3 | https://github.com/steipete/SweetCookieKit | MIT |
| pointfreeco/xctest-dynamic-overlay 1.9.0 | https://github.com/pointfreeco/xctest-dynamic-overlay | MIT |
| sparkle-project/Sparkle 2.9.6 | https://github.com/sparkle-project/Sparkle | MIT |
| migueldeicaza/SwiftTerm 1.12.0 | https://github.com/migueldeicaza/SwiftTerm | MIT |
| mana-am/matrix-swift 0.2.1 | https://github.com/mana-am/matrix-swift | Custom proprietary — commercial use granted, republishing the components as a reusable library is not. Consumed here, never vendored. |

Regenerate after any dependency change:
`jq -r '.pins[] | "\(.identity) \(.state.version // .state.branch)"' Tuist/Package.resolved`
then re-read each checkout's license header.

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
