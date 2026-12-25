# Enso

一份 TypeScript，网页、macOS、iOS 各用自己的原生控件。状态是信号，组件只跑一次，生命周期交给 Effect 的 Scope。

```ts
import { button, column, mount, signal, text } from "@monk-studio/enso"
import { bridge, NativeHost } from "@monk-studio/enso/native"
import { Effect } from "effect"

const App = Effect.gen(function* () {
  const count = signal(0)
  return yield* column({ padding: 20, gap: 8 },
    text({ size: 28 }, () => `${count()}`),          // 写成函数的属性会跟着信号变，只更新这一处
    button({ onPress: () => count.update((n) => n + 1) }, "加一"),
  )
})

mount(App, bridge.root).pipe(Effect.andThen(Effect.never), Effect.scoped, Effect.provide(NativeHost), Effect.runFork)
```

完整的例子在 `example/`：`app.ts` 是三个平台共用的任务清单，`native.ts`、`web.ts` 是各自的入口。

## 有什么

| 从哪里引 | 内容 |
| --- | --- |
| `@monk-studio/enso` | 信号、组件、列表、分页，和各平台都有的控件 |
| `…/mac` | 只有 macOS 才有的控件：长列表、菜单、面板、滑块……；`custom` 接 App 自己写的控件 |
| `…/system` | 系统能力的接口：网络、存盘、钥匙串、数据库、文件、通知、内购 |
| `…/native`、`…/dom` | 原生端和网页端的实现，只在入口文件里引 |
| `…/testing`、`…/testing-native`、`…/testing-system` | 内存里跑的 App、真 App 的测试驱动、假的系统能力 |
| `native/*.swift` | 原生端：桥、布局、控件。和 App 自己的 Swift 编在一起 |

网页端目前只有基础控件；`…/mac` 里的在网页和 iOS 上都还没有。

框架和平台之间只有四个操作：创建、设属性、插入、移除（`src/render.ts` 的 `HostOps`）。

## 在别的项目里用

```json
"dependencies": { "@monk-studio/enso": "file:~/@monk-studio/enso", "effect": "^4.2.2" }
```

- 项目的 `.npmrc` 里要写 `install-links=true`：照发布的样子拷一份进去。npm 默认用软链接，那样 `effect` 会出现两份。
- 改了这里的代码，`npm install` 和 `npm update` 都不会发现，要删掉 `node_modules/@monk-studio/enso` 再装。Finer Mac 里是 `npm run enso`，忘了的话它的测试会报错。
- 编原生 App：把 `node_modules/@monk-studio/enso/native/*.swift` 和 App 自己的 Swift 一起交给 `swiftc`，入口照着 `example/main.swift`。

## 加一个控件

只有一个 App 用得上的，留在那个 App 里：写一个实现 `Control` 的 Swift 类，登记到 `bridge.controls["名字"]`，TypeScript 里用 `custom("名字")` 取出来。

大家都用得上的，加在这里：`native/Mac.swift` 里写类并加一条 `case`，`src/mac.ts` 里声明它有哪些属性。`Control` 要实现三样：

- `flex`：布局信息，框架来管；
- `set(key, value)`：收到一个属性，不认识就返回 `false`；
- `natural(maxWidth)`：自己想要多大。

## 验证

```bash
npm run check && npm test
```

```bash
npm run test:mac
```

第二条编一个真的 Mac App，像用户一样操作它。`example/build.sh ios` 编 iOS 版，`npm run dev` 看网页版（任务清单在 `/tasks.html`）。
