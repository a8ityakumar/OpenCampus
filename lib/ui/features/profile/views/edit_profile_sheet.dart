import 'package:flutter/material.dart';

import '../../../../data/repositories/account_repository.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/feed_repository.dart';
import '../../../../data/repositories/profile_repository.dart';
import '../../../../domain/models/app_profile.dart';
import '../../../../core/utils/media_url_helper.dart';
import '../../../core/widgets/frosted_glass.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../feed/view_models/feed_view_model.dart';
import '../view_models/profile_view_model.dart';
import 'image_crop_preview_page.dart';

/// Shared modal bottom sheet for editing the signed-in user's banner, photo,
/// display name, handle, campus/details line, bio, and link.
abstract final class EditProfileSheet {
  /// Opens the profile editor sheet and returns the updated [AppProfile] when saved.
  static Future<AppProfile?> show(
    BuildContext context, {
    ProfileViewModel? viewModel,
    AuthRepository? authRepository,
    ProfileRepository? profileRepository,
    FeedRepository? feedRepository,
    AppProfile? initialProfile,
    AccountRepository? accountRepository,
    FeedViewModel? feedViewModel,
  }) async {
    assert(
      viewModel != null ||
          (authRepository != null &&
              profileRepository != null &&
              feedRepository != null),
      'Provide either an existing ProfileViewModel or repositories to build one.',
    );

    final ownsViewModel = viewModel == null;
    final activeViewModel = viewModel ??
        ProfileViewModel(
          authRepository: authRepository!,
          profileRepository: profileRepository!,
          feedRepository: feedRepository!,
        );

    activeViewModel.discardDraftMedia();
    final profile = activeViewModel.profile ?? initialProfile;
    final nameController =
        TextEditingController(text: profile?.displayName ?? '');
    final handleController =
        TextEditingController(text: profile?.username ?? '');
    final campusController =
        TextEditingController(text: profile?.campusTag ?? '');
    final websiteController =
        TextEditingController(text: profile?.websiteUrl ?? '');
    final bioController = TextEditingController(text: profile?.bio ?? '');

    AppProfile? savedProfile;

    try {
      savedProfile = await showModalBottomSheet<AppProfile>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) {
          final bottomInset = MediaQuery.of(sheetContext).viewInsets.bottom;
          return FrostedGlassSheet(
            child: ListenableBuilder(
              listenable: activeViewModel,
              builder: (sheetContext, _) {
              final theme = Theme.of(sheetContext);
              final hasExistingBanner =
                  (profile?.bannerUrl ?? '').trim().isNotEmpty;
              final showBannerUrl =
                  hasExistingBanner && !activeViewModel.clearBanner;
              final hasBannerPreview =
                  activeViewModel.pendingBannerBytes != null || showBannerUrl;

              return Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Edit Profile',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          height: 110,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHigh,
                            border: Border.all(
                              color: theme.colorScheme.outlineVariant,
                            ),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (activeViewModel.pendingBannerBytes != null)
                                Image.memory(
                                  activeViewModel.pendingBannerBytes!,
                                  fit: BoxFit.cover,
                                )
                              else if (showBannerUrl)
                                Image.network(
                                  MediaUrlHelper.thumbnailUrl(
                                    profile!.bannerUrl!.trim(),
                                    width: 720,
                                  ),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Center(
                                    child: Icon(Icons.broken_image_outlined),
                                  ),
                                )
                              else
                                Center(
                                  child: Text(
                                    'No banner image',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          TextButton.icon(
                            onPressed: activeViewModel.isSaving
                                ? null
                                : () async {
                                    final picked =
                                        await activeViewModel.pickBannerBytes();
                                    if (picked == null ||
                                        !sheetContext.mounted) {
                                      return;
                                    }
                                    final cropped =
                                        await ImageCropPreviewPage.show(
                                      sheetContext,
                                      imageBytes: picked.bytes,
                                      isCircle: false,
                                      title: 'Adjust banner',
                                    );
                                    if (cropped != null) {
                                      activeViewModel.setPendingBanner(
                                        cropped,
                                        'banner.png',
                                      );
                                    }
                                  },
                            icon: const Icon(
                              Icons.photo_library_outlined,
                              size: 18,
                            ),
                            label: Text(
                              hasBannerPreview ? 'Change Banner' : 'Add Banner',
                            ),
                          ),
                          if (hasBannerPreview)
                            TextButton(
                              onPressed: activeViewModel.isSaving
                                  ? null
                                  : activeViewModel.clearSelectedBanner,
                              child: Text(
                                'Remove',
                                style:
                                    TextStyle(color: theme.colorScheme.error),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: Column(
                          children: [
                            if (activeViewModel.pendingAvatarBytes != null)
                              Semantics(
                                image: true,
                                excludeSemantics: true,
                                label: 'Selected profile photo preview',
                                child: CircleAvatar(
                                  radius: 36,
                                  backgroundImage: MemoryImage(
                                    activeViewModel.pendingAvatarBytes!,
                                  ),
                                ),
                              )
                            else
                              UserAvatar(
                                name: profile?.primaryLabel ?? 'Member',
                                avatarUrl: profile?.avatarUrl,
                                radius: 36,
                              ),
                            TextButton(
                              onPressed: activeViewModel.isSaving
                                  ? null
                                  : () async {
                                      final picked = await activeViewModel
                                          .pickAvatarBytes();
                                      if (picked == null ||
                                          !sheetContext.mounted) {
                                        return;
                                      }
                                      final cropped =
                                          await ImageCropPreviewPage.show(
                                        sheetContext,
                                        imageBytes: picked.bytes,
                                        isCircle: true,
                                        title: 'Adjust photo',
                                      );
                                      if (cropped != null) {
                                        activeViewModel.setPendingAvatar(
                                          cropped,
                                          'avatar.png',
                                        );
                                      }
                                    },
                              child: const Text('Change Photo'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: nameController,
                        autofillHints: const <String>[AutofillHints.name],
                        decoration: const InputDecoration(
                          labelText: 'Name',
                          hintText: 'Aditya Kumar',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: handleController,
                        autofillHints: const <String>[AutofillHints.username],
                        decoration: const InputDecoration(
                          labelText: 'Username (optional)',
                          hintText: 'a8ityakumar',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: campusController,
                        decoration: const InputDecoration(
                          labelText: 'Details / Campus (optional)',
                          hintText: '18, Ghaziabad, ABESIT',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: bioController,
                        minLines: 3,
                        maxLines: 5,
                        decoration: const InputDecoration(
                          labelText: 'Bio (optional)',
                          hintText:
                              'I\'m a software developer\n• Sharing projects\n• Campus life',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: websiteController,
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(
                          labelText: 'Link (optional)',
                          hintText: 'github.com/username',
                        ),
                      ),
                      if (activeViewModel.errorMessage != null) ...[
                        const SizedBox(height: 12),
                        Semantics(
                          container: true,
                          liveRegion: true,
                          child: Text(
                            activeViewModel.errorMessage!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      FilledButton(
                        onPressed: activeViewModel.isSaving
                            ? null
                            : () async {
                                final ok = await activeViewModel.save(
                                  displayName: nameController.text,
                                  campusTag: campusController.text,
                                  username: handleController.text,
                                  bio: bioController.text,
                                  websiteUrl: websiteController.text,
                                );
                                if (ok && sheetContext.mounted) {
                                  final updatedProfile =
                                      activeViewModel.profile;
                                  if (updatedProfile != null) {
                                    await accountRepository
                                        ?.updateProfileSnapshot(updatedProfile);
                                  }
                                  await feedViewModel?.refresh(silent: true);
                                  if (sheetContext.mounted) {
                                    Navigator.of(sheetContext)
                                        .pop(updatedProfile);
                                  }
                                }
                              },
                        child: activeViewModel.isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  semanticsLabel: 'Saving profile',
                                ),
                              )
                            : const Text('Save Profile'),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          );
        },
      );
    } finally {
      activeViewModel.discardDraftMedia();
      if (ownsViewModel) {
        activeViewModel.dispose();
      }
      nameController.dispose();
      handleController.dispose();
      campusController.dispose();
      websiteController.dispose();
      bioController.dispose();
    }

    return savedProfile;
  }

  /// Picks a new banner immediately when empty, or offers Change / Remove actions.
  static Future<AppProfile?> pickOrManageBanner(
    BuildContext context, {
    required ProfileViewModel viewModel,
    required AppProfile profile,
    AccountRepository? accountRepository,
    FeedViewModel? feedViewModel,
  }) async {
    Future<AppProfile?> applyResult(bool ok) async {
      if (!ok) return null;
      final updated = viewModel.profile;
      if (updated != null) {
        await accountRepository?.updateProfileSnapshot(updated);
      }
      await feedViewModel?.refresh(silent: true);
      return updated;
    }

    Future<AppProfile?> pickCropAndSave() async {
      final picked = await viewModel.pickBannerBytes();
      if (picked == null || !context.mounted) return null;
      final cropped = await ImageCropPreviewPage.show(
        context,
        imageBytes: picked.bytes,
        isCircle: false,
        title: 'Adjust banner',
      );
      if (cropped == null) return null;
      final ok = await viewModel.saveBannerBytes(cropped, 'banner.png');
      return applyResult(ok);
    }

    final hasBanner = (profile.bannerUrl ?? '').trim().isNotEmpty;
    if (!hasBanner) {
      return pickCropAndSave();
    }

    AppProfile? updatedResult;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Change Banner'),
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    updatedResult = await pickCropAndSave();
                  },
                ),
                ListTile(
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: Theme.of(sheetContext).colorScheme.error,
                  ),
                  title: Text(
                    'Remove Banner',
                    style: TextStyle(
                      color: Theme.of(sheetContext).colorScheme.error,
                    ),
                  ),
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    final ok = await viewModel.removeSavedBanner();
                    updatedResult = await applyResult(ok);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
    return updatedResult;
  }
}
