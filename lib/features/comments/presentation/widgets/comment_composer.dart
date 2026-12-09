import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/api_error_l10n.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/utils/snackbar_helper.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/song.dart';
import '../../../../platform/base/music_platform.dart';
import '../../../../platform/base/platform_registry.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../providers/comments_provider.dart';
import '../providers/comments_settings_provider.dart';

/// 评论输入区。
///
/// 三道闸门，缺一不可：
/// 1. 设置里 [CommentsSettings.allowPosting] 关着 ⇒ 整块不渲染（默认关：
///    发评论是公开动作，用户没明确打开之前不该看到输入框）；
/// 2. 平台 [MusicPlatform.supportsCommentPosting] 为 false ⇒ 整块不渲染
///    （只读平台不该出现一个永远失败的发送按钮）；
/// 3. 当前平台没登录 ⇒ 渲染一条可点的登录提示，点击跳 /settings/accounts。
class CommentComposer extends ConsumerStatefulWidget {
  const CommentComposer({super.key, required this.song});

  final Song song;

  @override
  ConsumerState<CommentComposer> createState() => _CommentComposerState();
}

class _CommentComposerState extends ConsumerState<CommentComposer> {
  final TextEditingController _controller = TextEditingController();
  bool _sending = false;

  CommentKey get _key =>
      (platform: widget.song.platform, songId: widget.song.id);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final user = ref.read(authProvider).userFor(widget.song.platform);
    final notifier = ref.read(commentsProvider(_key).notifier);
    final ok = await notifier.post(
      text,
      authorName: user?.nickname ?? '',
      authorAvatar: user?.avatarUrl,
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (ok) {
      _controller.clear();
      showSuccessSnackBar(context, context.l10n.commentsSendSuccess);
      return;
    }
    final error = ref.read(commentsProvider(_key)).postError;
    // 平台抛的 ApiException 带着错误码，用它渲染当前语言的具体原因（登录过期 /
    // 太频繁 / 平台原话）；其余情况才回落到笼统的"发送失败"。
    final message = switch (error) {
      CommentPostThrottledException() => context.l10n.commentsTooFrequent,
      final ApiException apiError => apiErrorText(context, apiError),
      _ => context.l10n.commentsSendFailed,
    };
    showErrorSnackBar(
      context,
      message,
      action: SnackBarAction(
        label: context.l10n.commentsRetry,
        onPressed: () => unawaited(_send()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(commentsSettingsProvider);
    if (!settings.allowPosting) return const SizedBox.shrink();
    final platform = _platformOrNull();
    if (platform == null || !platform.supportsCommentPosting) {
      return const SizedBox.shrink();
    }
    final loggedIn = ref.watch(
      authProvider.select((s) => s.isLoggedIn(widget.song.platform)),
    );
    final posting = ref.watch(commentsProvider(_key).select((s) => s.posting));
    final busy = posting || _sending;

    if (!loggedIn) {
      return ListTile(
        key: const ValueKey('comments_login_prompt'),
        leading: const Icon(Icons.lock_outline),
        title: Text(context.l10n.commentsNeedLogin),
        subtitle: Text(context.l10n.commentsLoginToPost),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push('/settings/accounts'),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('comments_input'),
              controller: _controller,
              enabled: !busy,
              minLines: 1,
              maxLines: 3,
              textInputAction: TextInputAction.send,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => unawaited(_send()),
              decoration: InputDecoration(
                hintText: context.l10n.commentsLoginToPost,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            key: const ValueKey('comments_send'),
            tooltip: context.l10n.commentsSend,
            // 提交中禁用：连点会打三个请求，其中两个必然被平台限流拒绝。
            onPressed: busy || _controller.text.trim().isEmpty
                ? null
                : () => unawaited(_send()),
            icon: busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send),
          ),
        ],
      ),
    );
  }

  MusicPlatform? _platformOrNull() =>
      ref.read(commentsProvider(_key).notifier).platform ??
      _registryLookup();

  MusicPlatform? _registryLookup() {
    try {
      return PlatformRegistry.get(widget.song.platform);
    } catch (_) {
      return null;
    }
  }
}
