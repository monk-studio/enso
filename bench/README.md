# How fast is a long list?

The same app five times: 10,000 songs, one row each, made with UIKit, SwiftUI, Enso and React Native (once with `FlatList`, once with FlashList). They look the same, and the same code measures all of them from the inside ([`shared/Probe.swift`](shared/Probe.swift)).

Measured on 1 January 2027. Medians of 12 launches and 5 scrolling runs, taken in turns; lower is better.

## On an iPhone

iPhone 17 Pro, iOS 27.3.1, 120 frames a second.

| | UIKit | SwiftUI | **Enso** | RN FlatList | RN FlashList |
| --- | --- | --- | --- | --- | --- |
| **Scrolling**, 3,000 points a second | | | | | |
| Main thread per frame, mean | 1.06 ms | 3.00 ms | **1.00 ms** | 2.80 ms | 1.08 ms |
| 95th percentile | 2.25 ms | 7.86 ms | **2.20 ms** | 6.65 ms | 1.73 ms |
| The same kept on a fast core, mean | 0.13 ms | 0.49 ms | **0.11 ms** | 0.56 ms | 0.29 ms |
| 95th percentile | 0.27 ms | 1.18 ms | **0.25 ms** | 1.42 ms | 0.41 ms |
| CPU, all threads | 13% | 36% | **13%** | 52% | 45% |
| Missed frames, of 360 | 0 | 0 | **0** | 31 | 0 |
| **Scrolling**, 10,000 points a second | | | | | |
| Main thread per frame, mean | 2.20 ms | 4.60 ms | **1.98 ms** | 3.05 ms | 1.86 ms |
| 95th percentile | 3.23 ms | 8.35 ms | **2.90 ms** | 11.72 ms | 2.37 ms |
| The same kept on a fast core, mean | 0.25 ms | 1.50 ms | **0.23 ms** | 1.52 ms | 0.52 ms |
| 95th percentile | 0.37 ms | 2.45 ms | **0.32 ms** | 8.54 ms | 0.63 ms |
| CPU, all threads | 27% | 55% | **25%** | 45% | 62% |
| Missed frames, of 360 | 0 | 0 | **0** | 58 | 0 |
| **Memory** | | | | | |
| On the first screen | 16 MB | 18 MB | **22 MB** | 54 MB | 27 MB |
| After scrolling | 19 MB | 20 MB | **21 MB** | 113 MB | 53 MB |
| **Launch**, the app's own part | 59 ms | 81 ms | **69 ms** | 70 ms | 84 ms |

- FlatList misses frames, at the higher speed one in six. The others miss one now and then, or none.
- Enso needs about as much CPU as UIKit written by hand, and less than half of what SwiftUI needs. Against the React Native lists it is about a quarter at the lower speed, and 40 to 55% at the higher.
- **FlashList still has the better slow frames:** left to the system, its 95th percentile is lower than Enso's, and their means are about the same. Kept on a fast core, Enso's main thread needs less than half of FlashList's time.
- Enso launches as fast as FlatList and ahead of FlashList and SwiftUI. UIKit by hand is 9 ms ahead of Enso.
- After scrolling, Enso, UIKit and SwiftUI take about the same memory; on the first screen Enso takes 3 to 6 MB more.
- The iPhone stayed cool (`thermalState` nominal) in all runs, and nobody showed an empty row.

## In the simulator

iPhone 18 Pro, iOS 27.0, on an M1 Max, 60 frames a second.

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

- **The simulator runs on a Mac.** It compares the five with each other; for how fast they are, see the iPhone. At 120 Hz most frames bring no new row, so the median says little there, and the table has the mean.
- **The main thread is measured twice.** An M1 Max and an iPhone have fast and slow cores, and an app with little to do is often put on a slow one, so its times say as much about the core as about the app: on the iPhone, the same work takes Enso about nine times as long there. For the rows on a fast core, every app gets one more thread that only counts ([`shared/busy.c`](shared/busy.c)), which keeps it there. Everything else in the tables is without it, as the system does it for any app.
- **JIT is off for Enso** (`JSC_useJIT=0`). In the simulator JavaScriptCore would have one, on an iPhone it does not. React Native's Hermes has none anywhere.
- **Launch leaves out the time the system takes to load the app** (`load ms` in the output): on the iPhone 8 to 9 ms, and 12 for React Native; in the simulator between 250 and 300 for all of them. An app that links StoreKit takes 1.4 s longer to load in the simulator, and 3 ms longer on the Mac; on an iPhone it has not been measured.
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

On an iPhone that is connected, unlocked and in Developer Mode, after `build.sh`:

```bash
PROFILE=<a development profile for com.monk-studio.bench.* or *> ./phone.sh
```

```bash
PHONE=<the iPhone's ID> node run.mjs
```
