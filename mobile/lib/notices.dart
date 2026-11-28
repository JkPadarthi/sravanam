import 'package:material_ui/material_ui.dart';

/// One messenger above the navigator, so services (the player, in particular)
/// can surface a message without holding a BuildContext — the same job the web
/// client's `toast()` does.
final GlobalKey<ScaffoldMessengerState> messengerKey =
    GlobalKey<ScaffoldMessengerState>();

void showNotice(String message) {
  final messenger = messengerKey.currentState;
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
    );
}
