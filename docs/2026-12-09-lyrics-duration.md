# 歌词动画时长：自定义输入 + 每句自适应（Windows + Android）

日期：2026-12-09　版本：仍为 1.7.0（不升版本号）

## 一、起因

1. 时长只有 0 / 120 / 180 / 220 / 300 / 420 六档，不够用；
2. 固定时长在真实歌词里必然一会儿太快一会儿太慢：一句 1.2 秒时 420ms 吃掉三分之一，
   长句 6 秒时 120ms 又几乎看不见；
3. Android 悬浮窗从来没有行切换动画（见下）。

## 二、检查结论（Android 那半边）

android/app/src/main/kotlin/com/mconnect/mconnect/FloatingLyricsController.kt（1298 行）里
lyricText / nextText / translationText 都是 TextView，update() 只做 setText；
全文件零引用 lineAnimation / animationDurationMs / reduceMotion。
连“是否有动画”这一层都不存在，所以安卓一直是硬切。

另一处卡点：FloatingLyricsPayload.toJson(settings) 只发旧 11 个样式键，
设置进不了通道 —— 即使 Kotlin 读了也收不到。

## 三、规则（两端共用一份实现）

lib/core/lyrics/lyrics_transition_duration.dart：

    int resolve({smart, manualMs, lineStart, nextStart, text, lineIndexDelta})

判定顺序：

| 条件 | 结果 |
|---|---|
| lineIndexDelta > 1（拖动进度条跳行） | 0（硬切，避免整段飞入） |
| smart == false | manualMs.clamp(0, 1000) |
| manualMs == 0（用户关掉过渡） | 0 |
| 没有下一句（最后一行） | min(manualMs>0?manualMs:220, 600) |
| 其余 | span*0.22 + min(字数,24)*4，再夹到 [120, min(span*0.35, 600)] |

设计取舍：

* 下限 120ms —— 再快只是闪一下；
* 上限 600ms —— 再慢会挡住看下一句；
* 占比 ≤ 35% —— 过渡永远只是过渡，不抢歌词本身；
* 字数加成上限 24 字 —— 超长句不再无限加长。

## 四、协议

LyricsOverlayFrame.transitionDurationMs（键名 transitionDurationMs）：

| 值 | 含义 |
|---|---|
| -1（默认/缺省） | 不覆盖，沿用 configure 的 animationDurationMs |
| 0 | 这一帧硬切 |
| > 0 | 这一帧就用这个毫秒数 |

原生 ReadLyricsFrame 读它（ClampInt(-1, 1000)）；浮窗与任务栏在 Start() 前若 >= 0
就用它临时 Configure 一次 animator（transition/easing/reduceMotion 仍取 style）。

## 五、改动清单

Dart：

| 文件 | 改动 |
|---|---|
| lib/core/lyrics/lyrics_transition_duration.dart | 新增：时长策略 |
| lib/core/lyrics/lyrics_overlay_frame.dart | transitionDurationMs 字段 + JSON + copyWith |
| lib/features/floating_lyrics/data/floating_lyrics_models.dart | 两个 settings 新增 smartAnimationDuration（默认 true）；clampAnimationDurationMs 改为 clamp(0,1000)；FloatingLyricsPayload 发 6 个动画键 |
| .../providers/floating_lyrics_provider.dart | frameFor 计算每帧时长；浮窗/任务栏各算一次；_lastPushedLine 识别跳行 |
| .../providers/taskbar_lyrics_provider.dart | setSmartAnimationDuration |
| .../sinks/android_floating_lyrics_sink.dart | 负载带上 transitionDurationMs |
| .../lyrics_studio/lyrics_studio.dart | 时长区改成「预设 chips + 自定义输入 + 智能开关」 |
| lib/l10n/app_zh.arb / app_en.arb | 新增 7 条文案 |

Windows 原生：

* lyrics_types.h：LyricsFrame::transition_duration_ms = -1
* lyrics_channel_args.h：解析 transitionDurationMs
* floating_lyrics_window.cpp / taskbar_lyrics_window.cpp：按帧覆盖时长

Android：

* 新增 FloatingLyricsLineAnimator.kt（302 行）：19 个 id → 8 类原语，ValueAnimator + 4 种
  Interpolator，驱动 alpha / translationX / translationY / scaleX / scaleY / rotationY / clipBounds；
* FloatingLyricsController.kt（+93）：解析动画字段、换行播动画、seek 硬切、移除窗口时取消并复位。

## 六、Android 的已知取舍

1. 旧行淡出做不到：Android 只有一套 TextView，换行时旧文本已被替换，所以只驱动新行入场
   （fadeThrough 用“延后到 35% 再淡入”模拟）。要真正交叉淡出需要补一个 Bitmap 快照层。
2. glowSoft 的发光用“alpha 0→1 + 1.03→1 回缩”替代（图层化 shadow 会让整行转软件绘制）。
3. flip 用 scale 实现，不是 rotationY。
4. 首行不播动画，避免打开窗口时整行从透明冒出来。

## 七、门禁

| 项 | 结果 |
|---|---|
| flutter analyze --no-pub | 0 issue |
| flutter test --no-pub -j 1 | 全绿（详见 CHANGELOG） |
| flutter build windows --release | 通过 |
| flutter build apk --release --split-per-abi | 三个 ABI 通过 |

新增测试：

* test/lyrics_transition_duration_test.dart（10 条）：seek、关闭优先、非智能、无下一句、
  120 下限、600 上限、35% 上限、字数加成、非法句长；
* test/lyrics_smart_duration_settings_test.dart（8 条）：持久化往返、缺键默认、帧序列化；
* test/lyrics_studio_test.dart（+5 条）：自定义输入写入、超界夹紧、非法输入不落盘、
  chip 关智能、开关两表面独立。

## 八、验收方法

1. 设置 → 歌词窗口 → 动画时长：输入 237 → 点确认，滑入效果明显变快；
2. 打开「智能时长」→ 播一首快歌：短句过渡短、长句过渡长，且不会挡住下一句；
3. 拖动进度条跳行：应当直接换字（不做滑动）；
4. 原生日志 [paint] 行里的 duration= 会显示本次实际使用的毫秒数（浮窗）。

## 九、追加修复（同日 17:24）：染色最后 2-2.5 个字染不满

### 根因（GDI+ 兜底路径的坐标不一致）

`DrawTextLineGdiPlus` 把字形平移到了居中位置：

```cpp
offset_x = layout.X + (layout.Width - bounds.Width) * 0.5f - bounds.X;
```

但「已唱部分」的裁切框却从 `layout.X` 起、宽度取 `bounds.Width * progress`：

```cpp
graphics.SetClip(RectF(layout.X, layout.Y, bounds.Width * progress, layout.Height));
```

于是 `progress = 1.0` 时裁切右边界 = `layout.X + bounds.Width`，比字形右边界少
`(layout.Width - bounds.Width) / 2`（居中留白）。320 宽窗口 + 23px 字号时约 35px ≈
2-2.5 个汉字，且**每句固定少这么多**。Direct2D 路径用 `HitTestTextPosition` 逐字测量，
没有这个问题；Android 是按字符上色，也没有像素几何错。

### 修复

1. 新增 `GlyphLeft(layout, bounds, align, marquee_offset)`，平移与裁切**共用**同一个左边界；
2. 裁切宽 = `bounds.Width * Clamp01(progress)`，并与行矩形求交（右对齐/跑马灯不会出现负坐标）；
3. 顺手修掉 GDI+「永远居中、`line.align` 被忽略」的老问题；
4. Dart `playedFraction`：距下一句 ≤ 80ms（`kSweepCompleteLeadMs`）直接返回 1.0，保证末字必满；
5. Android `applyProgressSpans`：`progress >= 0.999` 时 `whole = total`（与 Dart 同义）。

### 诊断与验证

* 原生新增 `[sweep]` 轨迹行：`progress / glyph_left / glyph_w / sweep_w / row_right`，
  当 `progress > 0.9` 时输出，可直接看出裁切是否覆盖到行右边界；
* 新增 `test/lyrics_sweep_completion_test.dart`（6 条）：80ms 内返回 1.0、中段不受影响、
  未开始为 0、无下一句时同样补满。

## 十、刷新率/卡顿修复（同日 17:50）

### 查出的事实

| 事实 | 位置 | 说明 |
|---|---|---|
| `Initialize()` 硬编码 GDI+，全仓库 **0 处** `D2D1CreateFactory` | `lyrics_renderer.cpp` | Direct2D 是**死代码**：factory 永远为空，`CreateDirect2DTarget()` 立刻 false，降级分支永不触发 —— 不是"偶发回退"，是从来没启用过 |
| 每帧 `AddString` + `GetBounds` + `Path.Transform` | `DrawTextLineGdiPlus` | CJK 字形轮廓每帧重建，浮窗 3 块文本 ≈ 每帧十几次路径填充 |
| 每帧 `CreateTextLayout` | `DrawTextLineD2D` | 即使接上 D2D，逐帧整形也一样慢 |
| `TraceLine` 每次 `fopen/fwrite/fclose` | `lyrics_trace.cpp` | 渲染循环里插磁盘 IO |
| 定时器其实**已经**是自适应（过渡 16ms / 扫描 33ms / 空闲 500ms） | `OnFrameTick` | 所以卡顿不是节拍问题，是**单帧太贵** |

### 改动

1. **GDI+ 按行缓存**（`GdiTextCache`）：字形轮廓只在该行文本/字体/排版/尺寸变化时重建；
   逐帧只做「设裁切 → 平移 → 1~3 次 `FillPath`」，不再复制并 Transform 整条路径。
   缓存槽位：[0] 当前行、[1] 译文、[2] 下一句、[3] 过渡中的旧行。
2. **DirectWrite 布局缓存**（`Backend::layouts`，上限 8 条，键=文本+样式+盒宽高）：
   D2D 路径不再逐帧整形。
3. **真正启用 Direct2D**：`Initialize()` 里创建 `ID2D1Factory`（SINGLE_THREADED）与
   `IDWriteFactory`（SHARED），每个 HRESULT 都写进 `fallback_reason_`；
   `MCONNECT_LYRICS_D2D=0` 可立即回退 GDI+。
4. **空白面守卫**：D2D 第一帧后采样 alpha 通道，若整面全零且本帧有文本 → 判为 `blank surface`，
   永久降级 GDI+ 并重画。防止"启用后浮窗透明"这种比卡顿更糟的回归。
5. **trace 限流**：每秒最多 120 行，超出只记 `[trace] dropped=N`；`[sweep]` 不再逐帧写。
6. **`[perf]` 统计**：每 5 秒一条 `frames/avg_ms/max_ms/interval_ms/slow/renderer`，用来量化收益。
7. **Dart 锚点 200ms → 100ms**：染色更贴住播放位置，换行附近不再"追不上再跳一下"。

### 验收方法

1. 删除 `%LOCALAPPDATA%\com.mconnect\mconnect\lyrics-native-trace.on` 后正常使用（无 IO 干扰）；
2. 需要量化时再建这个空文件，播放 30 秒后看 `lyrics-native-trace.log`：
   - 第一行 `[renderer]` 应显示 `d2d`（若仍是 `gdiplus`，`reason=` 会写明 HRESULT）；
   - `[perf]` 的 `avg_ms` 应明显低于 `interval_ms`（33 或 16），`slow` 接近 0。
3. 主观：换行不再一顿；长句跑马灯、右对齐、翻译行都要看一遍。

## 十一、17:50 构建的两个回归与修复（18:16）

### 回归 1：点「播放预览」崩溃

崩溃转储：`%LOCALAPPDATA%\CrashDumps\mconnect.exe.32860.dmp`，
`0xc0000005` 在 `mconnect.exe+0x18a54`。用 `/MAP` 重建后反查符号：

```
crash rva 0x18a54
nearest symbol: BuildGdiTextCache + 0x3c4
```

反汇编该地址是 `movq (%rdi), %rcx` —— `std::unique_ptr<GraphicsPath>` 赋值时
销毁旧对象、读它的 vtable。也就是说 `cache->path` 里是一个野指针。

**根因**：为了省一次 `AddString`，我让 `GdiTextCache` 用 `std::unique_ptr` 跨帧持有
`GraphicsPath`，于是每一帧换行/换样式都会走"替换旧指针 → 删除旧对象"这条路；
一旦对象被提前释放（预览会切换 line_animator 与 preview 帧，缓存槽位被反复复用），
就是野指针解引用。

**修复**：`GdiTextCache` 改成**值成员** `Gdiplus::GraphicsPath path;` + `path.Reset()`，
重建只是清空并重新 `AddString`，既没有堆分配也没有销毁调用 —— 崩溃点从代码里消失了。

### 回归 2：任务栏白字消失、只剩染色

**根因**：缓存把「由 rect 推导的偏移」也一起缓存了（`offset_x/offset_y` 在构建时算好）。
任务栏会重排/滚动，`line.rect.left` 每帧都在变，但绘制仍用旧偏移 → 字形被画到裁切框外，
而染色条用的是当帧 rect → 结果只剩一条彩色文字。

**修复**：缓存只存「字形路径 + bounds」，**偏移每帧按当前 rect 现算**；
染色条的左边界跟着字形走（含跑马灯偏移），并顺手修掉 D2D 路径里
`HighlightOffsetX` 没有叠加跑马灯偏移的问题（滚动时染色会错位）。

### 另一份转储

同一时间还有 `mconnect.exe.6308.dmp`：`0xc0000005` 在 `flutter_windows.dll+0x3c16a`，
即之前修过的无障碍桥崩溃。`WM_GETOBJECT` 守卫与引擎视图子类化都还在（已复核），
所以需要确认：**不点预览、正常使用时是否也会崩**。若会，说明守卫还有一条未覆盖的入口，
按同一方法（`[renderer]`/转储）继续定位。

## 十二、任务栏文字整体消失（18:23 修复）

### 现象

任务栏歌词只剩背景色，文字完全不出现；悬浮窗当时仍正常。

### 根因（GDI+ 对象的构造顺序）

上一轮把按行缓存从 `unique_ptr<GraphicsPath>` 改成**值成员** `Gdiplus::GraphicsPath`：

```cpp
struct GdiTextCache { std::wstring key; Gdiplus::GraphicsPath path; ... };
struct Backend { GdiTextCache gdi_cache[4]; ... };
```

于是 `Gdiplus::GraphicsPath` 的构造函数在 **`std::make_unique<Backend>()` 那一刻**执行，
而当时的初始化顺序是：

```cpp
backend_ = std::make_unique<Backend>();   // 先构造 4 个 GraphicsPath
InitializeGdiPlus();                      // 之后才 GdiplusStartup
```

GDI+ 的规则是 **Startup 之前构造的对象永久无效**：`Reset()` / `AddString` 全部失败，
`BuildGdiTextCache` 每次都返回 false → 一个字都画不出来。而背景是 `DrawBackgroundGdiPlus`
里**临时**创建的 `GraphicsPath`（此时已 Startup），所以背景正常 —— 与现象完全一致。

旧版本之所以没事：`unique_ptr` 版本的对象是在 `BuildGdiTextCache` 里 **懒创建**的，天然在 Startup 之后。

### 修复

1. `Initialize()` 改成先 `InitializeGdiPlus()`、再 `make_unique<Backend>()`；
2. `BuildGdiTextCache` 里 `AddString` 失败时写一条 `[gdi] AddString status=N`，
   以后同类问题一眼可见（`GdiplusNotInitialized` = 2）。
3. 恢复 `[renderer] d2d|gdiplus reason=...` 日志（重贴文件时丢失过）。

## 十三、安装包要求管理员权限（18:37）

### 改了什么

`installer/mconnect.iss`：

| 项 | 之前 | 现在 |
|---|---|---|
| `PrivilegesRequired` | `lowest`（装到 `%LOCALAPPDATA%\Programs`） | **`admin`**（装到 `C:\Program Files`） |
| 降级选项 | 允许 | 不提供（默认无 `PrivilegesRequiredOverridesAllowed`） |
| 兜底检查 | 无 | `InitializeSetup` 里 `IsAdminInstallMode`，非提权直接提示并退出 |

### 关于"给 exe 加 requireAdministrator 清单"

试过用 `mt.exe` 改 Setup.exe 的内嵌清单：改完后 `requireAdministrator` 确实写进去了，
但 **Inno 的 Setup.exe 被截断**（19,660,478 字节 → 883,200 字节），安装器直接损坏。
原因是 Inno 6 把压缩后的安装数据**追加在 PE 映像之后**，而 `mt.exe -outputresource`
重写资源段时会丢掉这段附加数据。

Inno 6 的官方模型本来就是：**Setup.exe 清单固定 `asInvoker`，运行时用 `runas` 自我
重启提权**（这正是 `PrivilegesRequired=admin` 的含义）。所以最终采用官方模型：
双击 → UAC 弹窗 → 只有同意提权才进入安装向导；拒绝或无法提权时，`InitializeSetup`
会明确提示"需要管理员权限"，而不是装到一半报"拒绝访问"。

> 实测：在非提权的 shell 里启动该 Setup.exe，进程会停在提权阶段（UAC 不可见时表现为
> "operation was canceled by the user"），证明提权请求确实发出。

### 旧安装怎么办

`UsePreviousAppDir` 保持默认（是）：已装在 `%LOCALAPPDATA%\Programs\Mconnect` 的用户，
新安装器会**沿用旧目录**升级，不会出现两份；想迁到 `Program Files` 的话，先卸载旧版再装。

## 十四、安装器改为「启动器 + 内嵌安装包」（19:14）

### 为什么还要再加一层

`PrivilegesRequired=admin` 只让 Inno 在运行时用 `runas` 自我提权，但 **Setup.exe 在
任何脚本执行之前就要在 `%TEMP%` 下建 `is-XXXX.tmp`**。用户机器上这一步直接返回
`Error 5: 拒绝访问`，于是出现"既不弹 UAC、也装不上"的死局 —— 提权发生在建临时目录之后。

把清单直接改成 `requireAdministrator` 也不行：`mt.exe -outputresource` 会截断 Inno
追加在 PE 映像后的压缩数据（19.6 MB → 883 KB）。

### 方案：自己写一个 30 行的启动器

`installer/launcher/launcher.cpp`（Win32，无第三方依赖）：

1. 清单声明 `requireAdministrator`（`launcher.rc` 把 `launcher.manifest` 编成 RT_MANIFEST）
   → **双击即申请管理员权限**；
2. 把内嵌的 Inno 安装器（RCDATA 资源 101）释放到 `%ProgramData%\Mconnect\setup`，
   这个目录管理员一定可写；
3. 用该目录作为 `TMP`/`TEMP` 启动安装器（参数原样透传），等它结束后清理并返回其退出码。

构建入口：`installer/build-setup.bat`（ISCC → 拷成 payload.exe → rc 编资源 → cl 链接）。
中间产物已加进 `.gitignore`。

### 验证

| 项 | 结果 |
|---|---|
| 产物清单 | `requireAdministrator` 存在（自写清单，未截断） |
| 体积 | 18.88 MB（内嵌 19.66 MB 的 Inno 安装器） |
| 静默安装 | `Mconnect-Setup-1.7.0.exe /SILENT` → 退出码 **0**，安装完成，**没有再出现 Error 5** |
| 提权 | 非提权 shell 启动时进程停在提权阶段（UAC 不可见时报 canceled），说明请求已发出 |

### 目录说明

`UsePreviousAppDir` 保持默认：已装在 `%LOCALAPPDATA%\Programs\Mconnect` 的机器**原地升级**；
全新机器才会装到 `C:\Program Files\Mconnect`。

## 十五、启动器补图标与版本信息（19:18）

自写的启动器没有资源，所以资源管理器里显示成 Windows 默认图标。在
`installer/launcher/launcher.rc` 里补上：

```rc
1 ICON "..\app_icon.ico"          // 与安装器/应用同一枚图标（7 个尺寸，含 256x256）
1 VERSIONINFO                      // exe 属性里的 Mconnect / 1.7.0
```

验证：

* 最大尺寸（256x256，26,206 字节）的图标字节能在 exe 里找到；
* `ExtractAssociatedIcon` 取出的就是 Mconnect 图标（32x32 预览可见）；
* `VersionInfo`：`FileDescription = Mconnect 安装程序`、`FileVersion = 1.7.0`、`ProductName = Mconnect`。
