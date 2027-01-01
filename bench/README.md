# How fast is a long list?

The same app four times: 10,000 songs, one row each, made with UIKit, SwiftUI, Enso and React Native (with its `FlatList`). They look the same, and the same code measures all of them from the inside ([`shared/Probe.swift`](shared/Probe.swift)).

Measured on 1 January 2027. Medians of 12 launches and 5 scrolling runs, taken in turns; lower is better.

## On an iPhone

iPhone 17 Pro, iOS 27.3.1, 120 frames a second. Shorter is better; scrolling fast is 10,000 points a second.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="chart-dark.svg">
  <img src="chart-light.svg" width="880" alt="Bars for CPU, missed frames, main thread per frame, memory and launch. Enso is about level with UIKit, and ahead of SwiftUI and React Native's FlatList while scrolling. The numbers are in the table below.">
</picture>

- FlatList misses frames, at the higher speed one in six. The others miss one now and then, or none.
- Enso needs about as much CPU as UIKit written by hand, and less than half of what SwiftUI needs. Against FlatList it is about a quarter at the lower speed, and 55% at the higher.
- Enso launches as fast as FlatList and 12 ms ahead of SwiftUI. UIKit by hand is 9 ms ahead of Enso.
- After scrolling, Enso, UIKit and SwiftUI take about the same memory; on the first screen Enso takes 3 to 6 MB more.
- The iPhone stayed cool (`thermalState` nominal) in all runs, and nobody showed an empty row.

<details>
<summary>All the numbers</summary>

| | UIKit | SwiftUI | **Enso** | RN FlatList |
| --- | --- | --- | --- | --- |
| **Scrolling**, 3,000 points a second | | | | |
| Main thread per frame, mean | 1.06 ms | 3.00 ms | **1.00 ms** | 2.80 ms |
| 95th percentile | 2.25 ms | 7.86 ms | **2.20 ms** | 6.65 ms |
| The same kept on a fast core, mean | 0.13 ms | 0.49 ms | **0.11 ms** | 0.56 ms |
| 95th percentile | 0.27 ms | 1.18 ms | **0.25 ms** | 1.42 ms |
| CPU, all threads | 13% | 36% | **13%** | 52% |
| Missed frames, of 360 | 0 | 0 | **0** | 31 |
| **Scrolling**, 10,000 points a second | | | | |
| Main thread per frame, mean | 2.20 ms | 4.60 ms | **1.98 ms** | 3.05 ms |
| 95th percentile | 3.23 ms | 8.35 ms | **2.90 ms** | 11.72 ms |
| The same kept on a fast core, mean | 0.25 ms | 1.50 ms | **0.23 ms** | 1.52 ms |
| 95th percentile | 0.37 ms | 2.45 ms | **0.32 ms** | 8.54 ms |
| CPU, all threads | 27% | 55% | **25%** | 45% |
| Missed frames, of 360 | 0 | 0 | **0** | 58 |
| **Memory** | | | | |
| On the first screen | 16 MB | 18 MB | **22 MB** | 54 MB |
| After scrolling | 19 MB | 20 MB | **21 MB** | 113 MB |
| **Launch**, the app's own part | 59 ms | 81 ms | **69 ms** | 70 ms |

</details>

## In the simulator

iPhone 18 Pro, iOS 27.0, on an M1 Max, 60 frames a second, with JavaScriptCore's JIT, as it is by default there.

- On a fast core, a frame in Enso costs the main thread a little less than in UIKit written by hand, and a sixth to a fifth of what it costs in SwiftUI (medians).
- Enso launches about as fast as UIKit: 16 ms ahead of FlatList, 66 ms ahead of SwiftUI.
- It takes 8 to 12 MB more memory than UIKit and SwiftUI. 5 to 6 MB of that is the JIT, which an iPhone does not have.
- Nobody showed an empty row.

<details>
<summary>All the numbers</summary>

| | UIKit | SwiftUI | **Enso** | RN FlatList |
| --- | --- | --- | --- | --- |
| **Scrolling**, 3,000 points a second | | | | |
| Main thread per frame on a fast core, median | 0.8 ms | 3.2 ms | **0.6 ms** | 1.9 ms |
| 95th percentile | 1.1 ms | 4.0 ms | **1.0 ms** | 4.2 ms |
| Main thread per frame on whichever core, median | 1.4 ms | 4.3 ms | **1.6 ms** | 2.9 ms |
| 95th percentile | 3.1 ms | 5.8 ms | **2.9 ms** | 4.9 ms |
| CPU, all threads | 10% | 23% | **10%** | 27% |
| Missed frames, of 180 | 0 | 0 | **0** | 0 |
| **Scrolling**, 10,000 points a second | | | | |
| Main thread per frame on a fast core, median | 1.4 ms | 6.9 ms | **1.2 ms** | 2.2 ms |
| 95th percentile | 1.8 ms | 8.9 ms | **1.4 ms** | 16.7 ms |
| Main thread per frame on whichever core, median | 2.3 ms | 6.7 ms | **2.3 ms** | 3.9 ms |
| 95th percentile | 4.0 ms | 8.6 ms | **3.8 ms** | 17.3 ms |
| CPU, all threads | 14% | 40% | **15%** | 46% |
| Missed frames, of 180 | 0 | 0 | **0** | 7 |
| **Memory** | | | | |
| On the first screen | 17 MB | 20 MB | **28 MB** | 52 MB |
| After scrolling | 24 MB | 23 MB | **31 MB** | 125 MB |
| **Launch**, the app's own part | 102 ms | 170 ms | **104 ms** | 120 ms |

</details>

## On an Apple TV simulator

Another screen here: the same 10,000 songs as a grid of four columns, whose tiles grow when they have the focus. tvOS 27.0 on an M1 Max, 60 frames a second, with JavaScriptCore's JIT. It has not run on a real Apple TV, which is much slower, so only compare the versions with each other. Medians of 8 launches and 3 runs.

- On a fast core, a frame in Enso costs the main thread a little less than in UIKit written by hand, and a fifth to two fifths of what it costs in SwiftUI.
- Enso launches 16 ms ahead of SwiftUI and 21 ms behind UIKit.
- It takes 8 to 15 MB more memory than SwiftUI, and 18 to 19 MB more than UIKit. In the iPhone simulator 5 to 6 MB of such a gap was the JIT, which an Apple TV does not have either; here it was not measured apart.
- At 10 moves a second, Enso's focus got 18 rows down of the 20 asked for; UIKit's and SwiftUI's got all 20. At 5 a second, all three did.
- Nobody missed a frame or showed an empty place.

<details>
<summary>All the numbers</summary>

| | UIKit | SwiftUI | **Enso** |
| --- | --- | --- | --- |
| **Scrolling**, 3,000 points a second | | | |
| Main thread per frame on a fast core, mean | 0.37 ms | 1.00 ms | **0.26 ms** |
| 95th percentile | 1.18 ms | 2.85 ms | **1.06 ms** |
| CPU, all threads | 6.5% | 13.5% | **6.0%** |
| **Scrolling**, 10,000 points a second | | | |
| Main thread per frame on a fast core, mean | 0.72 ms | 2.47 ms | **0.51 ms** |
| 95th percentile | 1.23 ms | 3.71 ms | **1.06 ms** |
| CPU, all threads | 12.8% | 22.4% | **12.3%** |
| **Moving the focus down**, 5 rows a second | | | |
| Main thread per frame on a fast core, mean | 0.29 ms | 0.62 ms | **0.23 ms** |
| 95th percentile | 1.28 ms | 2.22 ms | **1.23 ms** |
| CPU, all threads | 4.9% | 6.6% | **5.4%** |
| **Moving the focus down**, 10 rows a second | | | |
| Main thread per frame on a fast core, mean | 0.49 ms | 1.12 ms | **0.37 ms** |
| 95th percentile | 1.76 ms | 2.79 ms | **1.29 ms** |
| CPU, all threads | 7.2% | 14.8% | **7.8%** |
| Rows moved, of 20 | 20 | 20 | **18** |
| **Memory** | | | |
| On the first screen | 18 MB | 22 MB | **37 MB** |
| After scrolling | 24 MB | 34 MB | **43 MB** |
| **Launch**, the app's own part | 160 ms | 197 ms | **182 ms** |

</details>

The focus is moved by the request that UIKit itself makes for the remote ([`tv/down.m`](tv/down.m)). With accessibility on, which tools that control a simulator turn on, one such move takes SwiftUI 1.6 seconds here, so `run.mjs` refuses to measure then.

```sh
TV=1 ./build.sh && TV=1 DEVICE=<simulator> node run.mjs 8 3
```

## What to know about these numbers

- **The simulator runs on a Mac.** It compares the four with each other; for how fast they are, see the iPhone. At 120 Hz most frames bring no new row, so the median says little there, and the table has the mean.
- **The main thread is measured twice.** An M1 Max and an iPhone have fast and slow cores, and an app with little to do is often put on a slow one, so its times say as much about the core as about the app: on the iPhone, the same work takes Enso about nine times as long there. For the rows on a fast core, every app gets one more thread that only counts ([`shared/busy.c`](shared/busy.c)), which keeps it there. Everything else in the tables is without it, as the system does it for any app.
- **The JIT is on in the simulator and not on the iPhone**, because that is how it is for anybody who develops and for anybody who uses the app. Measured with and without, it makes next to no difference to Enso's times, and takes 5 to 6 MB. React Native's Hermes has none anywhere.
- **Launch leaves out the time the system takes to load the app** (`load ms` in the output): on the iPhone 8 to 9 ms, and 12 for React Native; in the simulator between 250 and 300 for all of them. An app that links StoreKit takes 1.4 s longer to load in the simulator, and 3 ms longer on the Mac; on an iPhone it has not been measured.
- Enso builds only the rows that show before the first screen, and the spare ones above and below right after it. `FlatList` is told to begin with 14 rows, which fill the screen.
- An app is launched when its rows can be seen in the pixels, not when they are in their places: `FlatList` has them there some 15 ms earlier.
- The probe moves the list by itself, so many points per frame, after telling it that a finger took hold. Flinging it by hand is not the same.
- Every row is equally high and has no picture. React Native is set up as its documentation recommends for that: `getItemLayout`, memoized rows, a first render that fills the screen.

React Native 0.89.1, Enso 0.1.0, Xcode 27.2, all optimized builds.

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

This draws the picture above again:

```bash
node chart.mjs
```
