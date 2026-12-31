# How fast is a long list?

The same app five times: 10,000 songs, one row each, made with UIKit, SwiftUI, Enso and React Native (once with `FlatList`, once with FlashList). They look the same, and the same code measures all of them from the inside ([`shared/Probe.swift`](shared/Probe.swift)).

Measured on 31 December 2026 in the simulator (iPhone 18 Pro, iOS 27.0) on an M1 Max. Medians of 12 launches and 5 scrolling runs, taken in turns; lower is better.

| | UIKit | SwiftUI | **Enso** | RN FlatList | RN FlashList |
| --- | --- | --- | --- | --- | --- |
| **Scrolling**, 3,000 points a second | | | | | |
| Main thread per frame, median | 2.3 ms | 4.6 ms | **2.5 ms** | 2.8 ms | 1.9 ms |
| Main thread per frame, 95th percentile | 3.3 ms | 5.7 ms | **3.8 ms** | 4.9 ms | 3.3 ms |
| CPU, all threads | 13% | 24% | **15%** | 28% | 29% |
| **Scrolling**, 10,000 points a second | | | | | |
| Main thread per frame, median | 2.3 ms | 6.9 ms | **2.8 ms** | 3.5 ms | 2.2 ms |
| Main thread per frame, 95th percentile | 4.3 ms | 8.7 ms | **4.6 ms** | 16.4 ms | 3.0 ms |
| CPU, all threads | 15% | 42% | **20%** | 46% | 30% |
| Missed frames in 3 seconds | 0 | 0 | **0** | 2 | 0 |
| **Memory** | | | | | |
| On the first screen | 17 MB | 20 MB | **23 MB** | 52 MB | 28 MB |
| After scrolling | 24 MB | 24 MB | **25 MB** | 112 MB | 48 MB |
| **Launch**, the app's own part | 110 ms | 179 ms | **113 ms** | 131 ms | 146 ms |

- Enso launches about as fast as UIKit: 18 to 33 ms ahead of React Native, 65 ms ahead of SwiftUI.
- Scrolling in Enso costs a little more than in UIKit, and about half of what it costs in SwiftUI. FlashList asks less of the main thread, but has a second one at work: 1.5 to 2 times Enso's CPU.
- Nobody showed an empty row.

## What to know about these numbers

- **It is a simulator.** It compares the five with each other; it does not say how fast they are on an iPhone. The screen there runs at 60 Hz, not 120.
- **JIT is off for Enso** (`JSC_useJIT=0`). In the simulator JavaScriptCore would have one, on an iPhone it does not. React Native's Hermes has none anywhere.
- **Launch leaves out the time the system takes to load the app** (`load ms` in the output): between 250 and 300 ms for all of them. An app that links StoreKit takes 1.4 s longer to load in the simulator, and 3 ms longer on the Mac; on an iPhone it has not been measured.
- Enso builds only the rows that show before the first screen, and the spare ones above and below right after it. `FlatList` is told to begin with 14 rows, which fill the screen.
- An app is launched when its rows can be seen in the pixels, not when they are in their places: `FlatList` has them there some 15 ms earlier.
- The probe moves the list by itself, so many points per frame, after telling it that a finger took hold. Flinging it by hand is not the same.
- Every row is equally high and has no picture. React Native is set up as its documentation and FlashList's recommend for that: `getItemLayout`, memoized rows, a first render that fills the screen.

React Native 0.89.1, FlashList 2.3.3, Enso 0.1.0, Xcode 27.2, all optimized builds.

## Running it

```bash
./build.sh
```

```bash
DEVICE=<a booted simulator's ID> node run.mjs
```
