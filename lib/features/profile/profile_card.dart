import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../third_party/mornye/settings_rows.dart';
import 'profile_avatar.dart';
import 'user_profile.dart';

/// The listener's picture and name at the top of Settings. A tap edits them.
class ProfileCard extends ConsumerWidget {
  const ProfileCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider);
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final named = profile.name.isNotEmpty;
    return Material(
      color: colors.surfaceContainer,
      borderRadius: BorderRadius.circular(SettingsGroup.radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showNocDialog<void>(
          context,
          builder: (_) => const _ProfileEditor(),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
          child: Row(
            children: [
              ProfileAvatar(
                name: profile.name,
                photoPath: profile.photoPath,
                size: 64,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      named ? profile.name : 'Set up your profile',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleLarge,
                    ),
                    Text(
                      named ? 'Edit profile' : 'Add your name and a picture',
                      style: text.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                CupertinoIcons.forward,
                size: 18,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The name and the picture, changed together when saved.
class _ProfileEditor extends ConsumerStatefulWidget {
  const _ProfileEditor();

  @override
  ConsumerState<_ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends ConsumerState<_ProfileEditor> {
  late final _name = TextEditingController(
    text: ref.read(userProfileProvider).name,
  );
  Uint8List? _photo;
  bool _removePhoto = false;
  String? _problem;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final picked = await FilePicker.pickFile(type: FileType.image);
    if (picked == null) return;
    try {
      final photo = await prepareProfilePhoto(await picked.readAsBytes());
      if (!mounted) return;
      setState(() {
        _photo = photo;
        _removePhoto = false;
        _problem = null;
      });
    } on Exception {
      if (mounted) setState(() => _problem = "That picture couldn't be read.");
    }
  }

  Future<void> _save() async {
    try {
      await ref
          .read(userProfileProvider.notifier)
          .save(name: _name.text, photo: _photo, removePhoto: _removePhoto);
      if (mounted) Navigator.of(context).pop();
    } on Exception {
      if (mounted) {
        setState(() => _problem = "The picture couldn't be saved.");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final photoPath = _removePhoto
        ? null
        : ref.watch(userProfileProvider).photoPath;
    final problem = _problem;
    return NocDialogCard(
      title: 'Your profile',
      actions: [
        PillButton(label: 'Save', filled: true, onTap: _save),
        PillButton(label: 'Choose a picture', onTap: _pick),
        if (_photo != null || photoPath != null)
          PillButton(
            label: 'Remove the picture',
            onTap: () => setState(() {
              _photo = null;
              _removePhoto = true;
            }),
          ),
        PillButton(label: 'Cancel', onTap: () => Navigator.of(context).pop()),
      ],
      children: [
        Center(
          child: ValueListenableBuilder(
            valueListenable: _name,
            builder: (context, value, _) => ProfileAvatar(
              name: value.text,
              photo: _photo,
              photoPath: photoPath,
              size: 96,
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          maxLength: 40,
          decoration: const InputDecoration(labelText: 'Name', counterText: ''),
        ),
        const SizedBox(height: 8),
        Text(
          problem ?? 'Your name and picture stay on this device.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
