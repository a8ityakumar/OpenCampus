import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/utils/app_haptics.dart';
import '../../../../core/utils/media_url_helper.dart';
import '../../../../domain/models/media_kind.dart';
import '../../../../domain/models/post.dart';
import '../../../core/utils/count_formatter.dart';
import '../../../core/widgets/file_attachment_card.dart';
import '../../../core/widgets/frosted_glass.dart';
import '../../../core/widgets/image_carousel_view.dart';
import '../../../core/widgets/lazy_network_image.dart';
import '../../../core/widgets/role_badge.dart';
import '../../../core/widgets/user_avatar.dart';

/// Editorial social feed card / timeline row displaying a [Post], its media/file,
/// and interactive likes, comments, bookmarks, and link sharing.
class PostCard extends StatelessWidget {
  /// Creates a [PostCard].
  const PostCard({
    super.key,
    required this.post,
    required this.isOwner,
    required this.onToggleLike,
    required this.onOpenComments,
    this.canModerate = false,
    this.flatTimeline = false,
    this.isFollowing = false,
    this.onToggleBookmark,
    this.onShare,
    this.onAuthorTap,
    this.onOpenAttachment,
    this.onTogglePin,
    this.onEdit,
    this.onDelete,
    this.onToggleFollow,
    this.onMessage,
    this.onBlock,
    this.onReport,
  });

  /// The post rendered by this card.
  final Post post;

  /// Whether the signed-in user authored this post.
  final bool isOwner;

  /// Whether the signed-in viewer is an Owner or Admin with moderation access.
  final bool canModerate;

  /// Renders as a flat edge-to-edge timeline row instead of a boxed card.
  final bool flatTimeline;

  /// Whether the viewer currently follows the post author.
  final bool isFollowing;

  /// Called when the user taps the like button.
  final VoidCallback onToggleLike;

  /// Called when the user taps the comment button or post body.
  final VoidCallback onOpenComments;

  /// Called when the user taps the bookmark/save button.
  final VoidCallback? onToggleBookmark;

  /// Called when the user taps the share/copy-link button.
  final VoidCallback? onShare;

  /// Called when the user taps the author avatar or handle.
  final VoidCallback? onAuthorTap;

  /// Called when the user taps an attached file or image.
  final VoidCallback? onOpenAttachment;

  /// Called when an Owner or Admin chooses to pin/unpin this post.
  final VoidCallback? onTogglePin;

  /// Called when the post owner chooses to edit this post.
  final VoidCallback? onEdit;

  /// Called when the post author or staff moderator chooses to delete this post.
  final VoidCallback? onDelete;

  /// Called when the viewer taps Follow/Unfollow inside the 3-dot popup menu.
  final VoidCallback? onToggleFollow;

  /// Called when the viewer taps Message inside the 3-dot popup menu.
  final VoidCallback? onMessage;

  /// Called when the viewer taps Block inside the 3-dot popup menu.
  final VoidCallback? onBlock;

  /// Called when the viewer taps Report inside the 3-dot popup menu.
  final VoidCallback? onReport;

  String _formatTimestamp(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    if (diff.inDays < 7) return '${diff.inDays}d';
    return DateFormat('MMM d').format(dt);
  }

  String _compactCount(int count) => CountFormatter.compact(count);

  Future<void> _openPostOptionsMenu(BuildContext context) async {
    final handle = post.author.handleLabel;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final scheme = theme.colorScheme;
        final goldAccent = theme.brightness == Brightness.dark
            ? const Color(0xFFFAD15A)
            : const Color(0xFF704200);

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (canModerate && onTogglePin != null)
                  ListTile(
                    leading: Icon(
                      post.isPinned
                          ? Icons.push_pin_rounded
                          : Icons.push_pin_outlined,
                      color: post.isPinned ? goldAccent : null,
                    ),
                    title: Text(
                      post.isPinned ? 'Unpin post' : 'Pin post to top',
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onTogglePin!();
                    },
                  ),
                if (isOwner && onEdit != null)
                  ListTile(
                    leading: const Icon(Icons.edit_outlined),
                    title: const Text('Edit post'),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onEdit!();
                    },
                  ),
                if (!isOwner && onToggleFollow != null)
                  ListTile(
                    leading: Icon(
                      isFollowing
                          ? Icons.person_remove_outlined
                          : Icons.person_add_outlined,
                    ),
                    title: Text(
                      isFollowing ? 'Unfollow $handle' : 'Follow $handle',
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onToggleFollow!();
                    },
                  ),
                if (!isOwner && onMessage != null)
                  ListTile(
                    leading: const Icon(Icons.chat_bubble_outline_rounded),
                    title: Text('Message $handle'),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onMessage!();
                    },
                  ),
                if (onToggleBookmark != null)
                  ListTile(
                    leading: Icon(
                      post.isBookmarkedByMe
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_border_rounded,
                    ),
                    title: Text(
                      post.isBookmarkedByMe
                          ? 'Remove from saved'
                          : 'Save post',
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onToggleBookmark!();
                    },
                  ),
                if (onShare != null)
                  ListTile(
                    leading: const Icon(Icons.ios_share_rounded),
                    title: const Text('Share / Copy link'),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onShare!();
                    },
                  ),
                if (!isOwner) ...[
                  const Divider(height: 12),
                  ListTile(
                    leading: Icon(
                      Icons.block_rounded,
                      color: scheme.error,
                    ),
                    title: Text(
                      'Block $handle',
                      style: TextStyle(color: scheme.error),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      if (onBlock != null) {
                        onBlock!();
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Blocked $handle.')),
                        );
                      }
                    },
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.flag_outlined,
                      color: scheme.error,
                    ),
                    title: Text(
                      'Report post',
                      style: TextStyle(color: scheme.error),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      if (onReport != null) {
                        onReport!();
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Thanks — post reported for review.',
                            ),
                          ),
                        );
                      }
                    },
                  ),
                ],
                if ((isOwner || canModerate) && onDelete != null) ...[
                  const Divider(height: 12),
                  ListTile(
                    leading: Icon(
                      Icons.delete_outline_rounded,
                      color: scheme.error,
                    ),
                    title: Text(
                      isOwner ? 'Delete post' : 'Remove post (Moderation)',
                      style: TextStyle(
                        color: scheme.error,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onDelete!();
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final campusTag = post.author.campusTag.trim();
    final likedColor = isDark
        ? const Color(0xFFF91880)
        : const Color(0xFFE11D48);

    final identityLine = Wrap(
      spacing: 5,
      runSpacing: 1,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          post.author.handleLabel,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurface,
            letterSpacing: -0.1,
          ),
        ),
        RoleBadge(profile: post.author, compact: true),
        if (campusTag.isNotEmpty)
          Text(
            campusTag,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w400,
            ),
          ),
        Text(
          '· ${_formatTimestamp(post.createdAt)}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );

    final avatarWidget = onAuthorTap != null
        ? Semantics(
            button: true,
            label: 'View profile of ${post.author.handleLabel}',
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onAuthorTap,
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: UserAvatar(
                    name: post.author.primaryLabel,
                    avatarUrl: post.author.avatarUrl,
                    radius: 20,
                    decorative: true,
                  ),
                ),
              ),
            ),
          )
        : SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: UserAvatar(
                name: post.author.primaryLabel,
                avatarUrl: post.author.avatarUrl,
                radius: 20,
                decorative: true,
              ),
            ),
          );

    final pinnedAccent =
        isDark ? const Color(0xFFFAD15A) : theme.colorScheme.primary;

    final bodyIndent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (post.isPinned)
          Padding(
            padding: const EdgeInsets.only(left: 52, bottom: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.push_pin_rounded,
                  size: 12,
                  color: pinnedAccent,
                ),
                const SizedBox(width: 5),
                Text(
                  'Pinned announcement',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: pinnedAccent,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            avatarWidget,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: onAuthorTap != null
                            ? InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: onAuthorTap,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: 48,
                                  ),
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: identityLine,
                                  ),
                                ),
                              )
                            : ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: identityLine,
                                ),
                              ),
                      ),
                      IconButton(
                        tooltip: 'Post options',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: () => _openPostOptionsMenu(context),
                        icon: Icon(
                          Icons.more_vert_rounded,
                          size: 18,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  if (post.caption.trim().isNotEmpty) ...[
                    Text(
                      post.caption.trim(),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 15,
                        height: 1.38,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ],
                  if (post.hasAttachment) ...[
                    if (post.caption.trim().isNotEmpty)
                      const SizedBox(height: 10),
                    if (post.mediaKind == MediaKind.image &&
                        post.imageUrls.isNotEmpty)
                      Semantics(
                        button: true,
                        image: true,
                        excludeSemantics: true,
                        label: post.imageUrls.length > 1
                            ? 'Open ${post.imageUrls.length} image slideshow'
                            : 'Open image attachment ${post.fileName ?? ''}'
                                .trim(),
                        child: Container(
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainer,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: ImageSlideshowView(
                            height: (MediaQuery.sizeOf(context).width * 0.72)
                                .clamp(210.0, 380.0),
                            borderRadius: 16,
                            itemCount: post.imageUrls.length,
                            onTapSlide: onOpenAttachment == null
                                ? null
                                : (_) => onOpenAttachment!(),
                            itemBuilder: (context, index) {
                              final url = post.imageUrls[index];
                              return LazyNetworkImage(
                                url: MediaUrlHelper.thumbnailUrl(url),
                                width: double.infinity,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    FileAttachmentCard(
                                  fileName: post.fileName ?? 'Image',
                                  mediaKind: MediaKind.image,
                                  fileSizeLabel: post.formattedFileSize,
                                  onTap: onOpenAttachment,
                                ),
                              );
                            },
                          ),
                        ),
                      )
                    else if (MediaUrlHelper.videoThumbnailUrl(post) != null)
                      _VideoThumbnailCard(
                        thumbnailUrl: MediaUrlHelper.videoThumbnailUrl(post)!,
                        fileName: post.fileName ?? 'Video',
                        sizeLabel: post.formattedFileSize,
                        onTap: onOpenAttachment,
                      )
                    else
                      FileAttachmentCard(
                        fileName: post.fileName ?? 'Attachment',
                        mediaKind: post.mediaKind,
                        fileSizeLabel: post.formattedFileSize,
                        mimeType: post.mimeType,
                        onTap: onOpenAttachment,
                      ),
                  ],
                  const SizedBox(height: 2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _ActionButton(
                        icon: Icons.chat_bubble_outline_rounded,
                        color: theme.colorScheme.onSurfaceVariant,
                        label: _compactCount(post.commentCount),
                        semanticsLabel:
                            'Open comments, ${post.commentCount} comments',
                        onTap: onOpenComments,
                      ),
                      _ActionButton(
                        icon: post.isLikedByMe
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        color: post.isLikedByMe
                            ? likedColor
                            : theme.colorScheme.onSurfaceVariant,
                        label: _compactCount(post.likeCount),
                        labelColor: post.isLikedByMe ? likedColor : null,
                        toggled: post.isLikedByMe,
                        semanticsLabel:
                            '${post.isLikedByMe ? 'Unlike' : 'Like'} post, ${post.likeCount} likes',
                        onTap: onToggleLike,
                      ),
                      if (onToggleBookmark != null)
                        IconButton(
                          tooltip: post.isBookmarkedByMe
                              ? 'Remove from saved'
                              : 'Save post',
                          onPressed: onToggleBookmark,
                          icon: Icon(
                            post.isBookmarkedByMe
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_border_rounded,
                            size: 19,
                            color: post.isBookmarkedByMe
                                ? theme.colorScheme.onSurface
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      if (onShare != null)
                        IconButton(
                          tooltip: 'Copy link',
                          onPressed: onShare,
                          icon: Icon(
                            Icons.ios_share_rounded,
                            size: 18,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );

    if (flatTimeline) {
      return InkWell(
        onTap: onOpenComments,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: bodyIndent,
        ),
      );
    }

    return FrostedGlassSurface(
      borderRadius: 24,
      blurSigma: 16,
      onTap: onOpenComments,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: bodyIndent,
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.color,
    required this.label,
    required this.semanticsLabel,
    required this.onTap,
    this.labelColor,
    this.toggled,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String semanticsLabel;
  final VoidCallback onTap;
  final Color? labelColor;
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      toggled: toggled,
      excludeSemantics: true,
      label: semanticsLabel,
      child: InkWell(
        onTap: () {
          AppHaptics.selection();
          onTap();
        },
        borderRadius: BorderRadius.circular(999),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: labelColor ?? theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VideoThumbnailCard extends StatelessWidget {
  const _VideoThumbnailCard({
    required this.thumbnailUrl,
    required this.fileName,
    required this.sizeLabel,
    required this.onTap,
  });

  final String thumbnailUrl;
  final String fileName;
  final String? sizeLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = <String>['MP4', if (sizeLabel != null) sizeLabel!].join(' • ');

    return Semantics(
      button: true,
      excludeSemantics: true,
      label: 'Play video $fileName, $meta',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF0B0B0F),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: theme.colorScheme.outlineVariant,
                width: 0.8,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(17.5),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: LazyNetworkImage(
                      url: thumbnailUrl,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const ColoredBox(
                        color: Color(0xFF111216),
                      ),
                    ),
                  ),
                  FrostedGlassSurface(
                    borderRadius: 999,
                    blurSigma: 12,
                    tintColor: const Color(0xFF0C0D10),
                    backgroundOpacity: 0.36,
                    showBorder: false,
                    showShadow: false,
                    child: const SizedBox(
                      width: 54,
                      height: 54,
                      child: Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 32,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 10,
                    bottom: 10,
                    child: FrostedGlassSurface(
                      borderRadius: 12,
                      blurSigma: 12,
                      tintColor: const Color(0xFF0C0D10),
                      backgroundOpacity: 0.40,
                      showBorder: false,
                      showShadow: false,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.videocam_rounded,
                            size: 13,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            meta,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
