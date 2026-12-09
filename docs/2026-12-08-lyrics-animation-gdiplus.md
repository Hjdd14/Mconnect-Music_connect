# 歌词动画失效的真正原因：GDI+ 兜底渲染路径丢掉了过渡几何（2026-12-07 19:25）

## 一、取证结果（用户机器，19:18 那次运行）

`lyrics-native-trace.log` 计数：`configure=227`、`frame=14`、`paint=220`、`renderer=2`。

```
[renderer] gdiplus                     ← 这台机器走的是 GDI+ 兜底，不是 Direct2D
[frame] active=true resolved=fade duration=220 reduceMotion=false text=我想说你我之间 是怦然心动
[paint] t=0.072727 new=0.309104 old=0.690896
[paint] t=0.145455 new=0.556708 old=0.443292
[paint] t=0.286364 new=0.884717 old=0.115283
...                                     ← 220ms 内画了 ~15 帧
```

也就是说：**动画在算、在画、透明度也在变**，但用户看到的仍是硬切。

## 二、根因

`DrawContentBlockGdiPlus()` 的签名只有 `alpha` 和一个恒为 0 的 `dy`：

```cpp
void DrawContentBlockGdiPlus(..., double alpha, double dy)
```

而 Direct2D 那条路径的签名是 `(alpha, dx, dy, scale_x, scale_y, clip, clip_from_left)`。
于是**只要落到 GDI+ 兜底，位移/缩放/擦除全部被丢掉**：

| 过渡 | 只靠 alpha 的 GDI+ 表现 |
|---|---|
| 淡入 fade | 能看出来（所以这个“似乎有效”） |
| 左滑入/右滑入/上滑入/下滑入 | 没有位移 → 瞬间换字 |
| 左推挤/右推挤 | `new_alpha` 恒为 1 → **纯硬切** |
| 横向/纵向翻转、缩放进入/退出 | 没有缩放 → 瞬间换字 |
| 左/右擦除 | 没有 clip → 瞬间换字 |

这正好解释“无论选什么动画都没用”：除了 fade，全都退化成硬切。

## 三、修复

`windows/runner/lyrics/lyrics_renderer.cpp`：

1. `DrawContentBlockGdiPlus` 补齐几何参数 `(alpha, dx, dy, scale_x, scale_y, clip_fraction, clip_from_left)`；
2. 内部用 `Graphics::Save/Restore` + 以内容中心为原点的 `Matrix`（translate → scale → translate back → translate by dx*w, dy*h），擦除用 `SetClip` 实现；
3. 两处调用改为传 `transition.old_*` / `transition.new_*`；
4. 顺手删掉“整块内容按窗口宽高平移”的历史补丁（它会在计时器停摆时把字推出位图），窗口级过渡仍走 alpha/scale。

同时新增诊断：`[renderer] gdiplus reason=<Direct2D 失败原因>`，用来判断以后能不能把 D2D 修通（修通后动画质量更高）。

## 四、验证方法

装 19:25 的包 → 悬浮窗行动画选「左滑入」→ 播歌。预期：新一行从右侧滑入、旧行向左滑出；
日志里 `[paint]` 的 `new_dx` 会从 1 衰减到 0（下一版会把 dx 也写进 paint 行）。
