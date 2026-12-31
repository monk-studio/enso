# How fast is a long list?

The same app five times: 10,000 songs, one row each, made with UIKit, SwiftUI, Enso and React Native (once with `FlatList`, once with FlashList). They look the same, and the same code measures all of them from the inside ([`shared/Probe.swift`](shared/Probe.swift)).

Measured on 1 January 2027 in the simulator (iPhone 18 Pro, iOS 27.0) on an M1 Max. Medians of 12 launches and 5 scrolling runs, taken in turns; lower is better.

| | UIKit | SwiftUI | **Enso** | RN FlatList | RN FlashList |
| --- | --- | --- | --- | --- | --- |
| **Scrolling**, 3,000 points a second | | | | | |
| Main thread per frame on a fast core, median | 0.8 ms | 3.4 ms | **0.7 ms** | 1.9 ms | 1.0 ms |
| 95th percentile | 1.1 ms | 4.0 ms | **0.9 ms** | 3.9 ms | 1.4 ms |
| Main thread per frame on whichever core, median | 2.3 ms | 4.7 ms | **2.2 ms** | 2.8 ms | 1.9 ms |
| 95th percentile | 3.5 ms | 6.0 ms | **3.3 ms** | 5.1 ms | 2.6 ms |
| CPU, all threads | 13% | 24% | **13%** | 30% | 31% |
| **Scrolling**, 10,000 points a second | | | | | |
| Main thread per frame on a fast core, median | 1.3 ms | 6.6 ms | **1.1 ms** | 2.2 ms | 1.7 ms |
| 95th percentile | 1.7 ms | 8.5 ms | **1.4 ms** | 16.5 ms | 2.1 ms |
| Main thread per frame on whichever core, median | 2.9 ms | 6.9 ms | **2.6 ms** | 3.4 ms | 2.4 ms |
| 95th percentile | 4.3 ms | 8.8 ms | **4.0 ms** | 16.5 ms | 3.0 ms |
| CPU, all threads | 17% | 41% | **17%** | 46% | 33% |
| Missed frames in 3 seconds | 0 | 0 | **0** | 1 | 0 |
| **Memory** | | | | | |
| On the first screen | 16 MB | 20 MB | **23 MB** | 52 MB | 27 MB |
| After scrolling | 24 MB | 24 MB | **25 MB** | 111 MB | 47 MB |
| **Launch**, the app's own part | 105 ms | 173 ms | **106 ms** | 122 ms | 140 ms |

- On a fast core, a frame in Enso costs the main thread a little less than in UIKit written by hand, and a sixth to a fifth of what it costs in SwiftUI (medians).
- There, Enso's main thread is also done sooner than FlashList's. Left to the system, FlashList's is done sooner: it keeps two threads busy, with about twice Enso's CPU, and that seems to earn it a fast core more often.
- Enso launches about as fast as UIKit: 16 to 34 ms ahead of React Native, 67 ms ahead of SwiftUI.
- Nobody showed an empty row.

## What to know about these numbers

- **It is a simulator.** It compares the five with each other; it does not say how fast they are on an iPhone. The screen there runs at 60 Hz, not 120.
- **The main thread is measured twice.** The M1 Max has fast and slow cores, and an app with little to do is often put on a slow one, so its times say as much about the core as about the app. For the first pair of rows, every app gets one more thread that only counts ([`shared/busy.c`](shared/busy.c)), which keeps it on the fast cores. The second pair, and everything else in the table, is without it. Which of the two an iPhone comes closer to has not been measured.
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
