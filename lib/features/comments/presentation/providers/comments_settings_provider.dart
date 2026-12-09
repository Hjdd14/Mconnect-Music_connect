import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

const _commentsBoxName = 'settings';
const _commentsKey = 'comments_settings';

/// 评论区的两个开关。
///
/// 默认值是有意的，不是随手填的：
/// * [enabled] 默认 **true** —— 评论是这个版本的主功能，装上就该看得见；
/// * [allowPosting] 默认 **false** —— 发出去的是一条带账号身份的公开内容，
///   用户没在设置里明确打开之前，界面上不该出现输入框（关掉时只读，不是关掉评论）。
@immutable
class CommentsSettings {
  final bool enabled;
  final bool allowPosting;

  const CommentsSettings({this.enabled = true, this.allowPosting = false});

  CommentsSettings copyWith({bool? enabled, bool? allowPosting}) {
    return CommentsSettings(
      enabled: enabled ?? this.enabled,
      allowPosting: allowPosting ?? this.allowPosting,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'allowPosting': allowPosting,
  };

  /// 缺字段时回落到默认值：老版本存下来的 JSON 没有这两个键，
  /// 不能因此把评论入口当成"用户关掉了"。
  static CommentsSettings fromJson(dynamic value) {
    if (value is! Map) return const CommentsSettings();
    return CommentsSettings(
      enabled: value['enabled'] != false,
      allowPosting: value['allowPosting'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CommentsSettings &&
          runtimeType == other.runtimeType &&
          enabled == other.enabled &&
          allowPosting == other.allowPosting;

  @override
  int get hashCode => Object.hash(enabled, allowPosting);

  @override
  String toString() => 'CommentsSettings(enabled: $enabled, posting: $allowPosting)';
}

/// 读/写评论设置的存储 seam，形状照抄 [AudioEffectsSettingsStore]：
/// 生产写 Hive，widget 测试 override 成内存实现。
///
/// 理由与 audio_effects 那一份完全相同（那里有实测记录）：UI 回调里的
/// `Hive.openBox(...).put(...)` 是 fire-and-forget，它的 continuation 会留在
/// FakeAsync 队列里，文件级 tearDown 的 `Hive.close()` 因此一直等它。
abstract class CommentsSettingsStore {
  /// `null` = 没存过 ⇒ 用 [CommentsSettings] 的默认值。
  Object? read();

  Future<void> write(Map<String, dynamic> json);
}

class HiveCommentsSettingsStore implements CommentsSettingsStore {
  const HiveCommentsSettingsStore();

  @override
  Object? read() {
    try {
      return Hive.box(_commentsBoxName).get(_commentsKey);
    } catch (e, s) {
      debugPrint('CommentsSettingsStore read failed: $e');
      debugPrint('$s');
      return null;
    }
  }

  @override
  Future<void> write(Map<String, dynamic> json) async {
    try {
      final box = await Hive.openBox(_commentsBoxName);
      await box.put(_commentsKey, json);
    } catch (e, s) {
      debugPrint('CommentsSettingsStore write failed: $e');
      debugPrint('$s');
    }
  }
}

/// 测试实现：不碰 Hive；[writes] 记录每一次落盘请求。
class MemoryCommentsSettingsStore implements CommentsSettingsStore {
  MemoryCommentsSettingsStore([this._value]);

  Object? _value;

  Object? get value => _value;

  final List<Map<String, dynamic>> writes = <Map<String, dynamic>>[];

  @override
  Object? read() => _value;

  @override
  Future<void> write(Map<String, dynamic> json) async {
    _value = json;
    writes.add(json);
  }
}

/// 注入点：生产用 Hive；widget 测试 override 成内存实现。
final commentsSettingsStoreProvider = Provider<CommentsSettingsStore>(
  (ref) => const HiveCommentsSettingsStore(),
);

final commentsSettingsProvider =
    StateNotifierProvider<CommentsSettingsNotifier, CommentsSettings>((ref) {
      return CommentsSettingsNotifier(
        ref.read(commentsSettingsStoreProvider),
      );
    });

class CommentsSettingsNotifier extends StateNotifier<CommentsSettings> {
  /// 与 AudioEffectsSettingsNotifier 一样允许零参数：plain `test()` 里没有
  /// FakeAsync，真实 Hive I/O 能正常完成。
  CommentsSettingsNotifier([CommentsSettingsStore? store])
    : _store = store ?? const HiveCommentsSettingsStore(),
      super(const CommentsSettings()) {
    _load();
  }

  final CommentsSettingsStore _store;

  void _load() {
    final raw = _store.read();
    if (!mounted) return;
    state = CommentsSettings.fromJson(raw);
  }

  /// 评论入口总开关。关掉之后播放页不渲染入口按钮，也就不会发起任何请求。
  Future<void> setEnabled(bool enabled) {
    return _save(state.copyWith(enabled: enabled));
  }

  Future<void> setAllowPosting(bool allow) {
    return _save(state.copyWith(allowPosting: allow));
  }

  Future<void> _save(CommentsSettings settings) async {
    state = settings;
    // 存储自己吞异常（同 AudioEffectsSettingsStore 的约定）：一次落盘失败
    // 不该让 UI 抛错。
    await _store.write(settings.toJson());
  }
}
