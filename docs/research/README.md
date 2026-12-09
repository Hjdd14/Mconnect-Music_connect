# docs/research — 2026-11-18 调研包索引

本轮任务：**只调研，不改代码**（`git status` 仅新增 `docs/research/` 与 `tool/`，`lib/`、`pubspec.yaml`、`test/`、`android/`、`windows/` 零改动）。

| 文档 | 内容 | 规模 |
|---|---|---|
| [2026-11-18-comments-integration-plan.md](2026-11-18-comments-integration-plan.md) | **总方案**：三平台评论接入设计、统一模型、接口扩展、UI、风险、7 人日排期 | 9.4 KB |
| [2026-11-18-optimization-audit.md](2026-11-18-optimization-audit.md) | 代码库优化点审计（P0=0；4×P1 桌面测试盲区/路由堆叠/无恢复路径/无网络感知；2×P2） | 39 KB |
| [2026-11-18-market-features.md](2026-11-18-market-features.md) | 市面音乐软件功能调研 → 可借鉴清单（含「已有别重复做」核对表） | 11 KB |
| [2026-11-18-comments-netease.md](2026-11-18-comments-netease.md) | 网易云评论接口实测（读/写/分页/参数位置矩阵/weapi 复现） | 720 行 |
| [2026-11-18-comments-qq.md](2026-11-18-comments-qq.md) | QQ音乐评论接口实测（musicu 模块与方法名、BizId 陷阱、分页语义） | 27.9 KB |
| [2026-11-18-comments-kugou.md](2026-11-18-comments-kugou.md) | 酷狗评论接口实测（cmtlist 签名、mixsongid 映射、发评论通道） | 23.4 KB |

探针脚本（可直接复跑，Node 24 / Python 3.14，无第三方依赖）：

- `tool/probe/lead/` —— lead 的独立复核脚本（对本报告每条关键结论的二次验证）
- `tool/probe/netease/`、`tool/probe/qq/`、`tool/probe/kugou/` —— 各平台矩阵探针与原始响应
- `tool/probe/audit/` —— 覆盖率/异常吞咽扫描脚本

**读法建议**：先看 integration-plan，再按需要翻三份平台原始报告；优化与市场两块互相独立。
