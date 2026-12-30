// From Mornye (lib/screens/settings/profile_edit_page.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the phone's glass look, with NocTune's profile and dialogs.

import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../features/profile/profile_avatar.dart';
import '../../../features/profile/user_profile.dart';
import '../../../features/settings/settings_actions.dart';
import '../../../features/settings/settings_page_frame.dart';
import '../action_button.dart';
import '../settings_rows.dart';

/// The form behind Edit profile: the name and the photo.
class ProfileEditPage extends ConsumerStatefulWidget {
  const ProfileEditPage({super.key});

  @override
  ConsumerState<ProfileEditPage> createState() => _ProfileEditPageState();
}

class _ProfileEditPageState extends ConsumerState<ProfileEditPage> {
  late final UserProfile _saved = ref.read(userProfileProvider);
  late final _name = TextEditingController(text: _saved.name);
  Uint8List? _photo;
  bool _removePhoto = false;
  bool _busy = false;
  bool _nameChanged = false;

  bool get _hasChanges =>
      _nameChanged ||
      _photo != null ||
      (_removePhoto && _saved.photoPath != null);

  @override
  void initState() {
    super.initState();
    _name.addListener(_onNameChanged);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  // Rebuilds only when typing first changes the name or undoes the change.
  void _onNameChanged() {
    final changed = _name.text.trim() != _saved.name.trim();
    if (changed != _nameChanged) setState(() => _nameChanged = changed);
  }

  Future<void> _close() async {
    if (_busy) return;
    final discard = await confirmSetting(
      context,
      title: tr('Discard Changes?'),
      message: [tr('You have unsaved changes. Do you want to discard them?')],
      confirm: tr('Discard'),
    );
    if (discard && mounted) Navigator.of(context).pop();
  }

  Future<void> _pickPhoto() async {
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.pickFile(type: FileType.image);
      if (picked == null) return;
      final photo = await prepareProfilePhoto(await picked.readAsBytes());
      if (!mounted) return;
      setState(() {
        _photo = photo;
        _removePhoto = false;
      });
    } catch (_) {
      if (!mounted) return;
      showSettingsMessage(
        context,
        tr('Choose a valid image smaller than 20 MB.'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _busy = true);
    try {
      await ref
          .read(userProfileProvider.notifier)
          .save(name: _name.text, photo: _photo, removePhoto: _removePhoto);
      // Back to the profile. Opened as a pane's only route, it stays.
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (!mounted) return;
      showSettingsMessage(
        context,
        tr('Could not save your profile. Please try again.'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasPhoto =
        _photo != null || (!_removePhoto && _saved.photoPath != null);
    return PopScope(
      canPop: !_busy && !_hasChanges,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_close());
      },
      child: SettingsPageFrame(
        title: tr('Edit profile'),
        children: [
          const SizedBox(height: 16),
          Center(
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _name,
              builder: (context, value, _) => ProfileAvatar(
                name: value.text,
                photo: _photo,
                photoPath: _removePhoto ? null : _saved.photoPath,
                size: 128,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: MornyeActionButton(
              kind: MornyeActionKind.glass,
              icon: CupertinoIcons.photo_on_rectangle,
              label: tr('Choose photo'),
              onPressed: _busy ? null : _pickPhoto,
            ),
          ),
          SettingsReveal(
            visible: hasPhoto,
            child: Center(
              child: TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _photo = null;
                        _removePhoto = true;
                      }),
                child: Text(tr('Remove photo')),
              ),
            ),
          ),
          const SizedBox(height: 24),
          SettingsGroup(
            children: [
              Padding(
                padding: const EdgeInsets.all(20),
                child: TextField(
                  controller: _name,
                  enabled: !_busy,
                  maxLength: 50,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _busy ? null : _save(),
                  decoration: InputDecoration(
                    labelText: tr('Name'),
                    hintText: tr('Your name'),
                    filled: false,
                    contentPadding: EdgeInsets.zero,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    counterText: '',
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
            child: MornyeActionButton(
              icon: CupertinoIcons.check_mark,
              label: tr('Save'),
              onPressed: _busy ? null : _save,
            ),
          ),
        ],
      ),
    );
  }
}
