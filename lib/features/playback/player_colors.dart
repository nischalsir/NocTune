import 'package:flutter/material.dart';

/// The player's own ink: white on dark, near black on light.
extension PlayerColors on BuildContext {
  bool get _playerLight => Theme.of(this).brightness == Brightness.light;

  /// Text, icons and lines.
  Color get playerInk => _playerLight ? const Color(0xFF14161B) : Colors.white;
}
