import 'package:shared_preferences/shared_preferences.dart';

/// Small per-account list preferences for actions that are deliberately local
/// to this device. Archive and delete are server-backed (see the Supabase RPCs);
/// "mark as unread" is a view override that clears as soon as the chat is
/// opened, so it stays local instead of mutating shared message read state.
class ChatListState {
  ChatListState._();

  static String _key(String? accountId) =>
      'chat_list_marked_unread_${accountId ?? 'anon'}';

  static Future<Set<String>> loadMarkedUnread(String? accountId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_key(accountId))?.toSet() ?? <String>{};
  }

  static Future<void> setMarkedUnread(
    String? accountId,
    String conversationId,
    bool marked,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _key(accountId);
    final ids = (prefs.getStringList(key) ?? <String>[]).toSet();
    if (marked) {
      ids.add(conversationId);
    } else {
      ids.remove(conversationId);
    }
    await prefs.setStringList(key, ids.toList());
  }
}
