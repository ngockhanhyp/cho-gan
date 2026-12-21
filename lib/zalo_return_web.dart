import 'dart:convert';

import 'package:web/web.dart' as web;

const zaloWebReturnKey = 'passy.zalo.return';

/// Đọc rồi xóa kết quả mà trang zalo-callback.html cất lại (code, state, error).
Map<String, String>? takeZaloWebReturn() {
  try {
    final storage = web.window.localStorage;
    final raw = storage.getItem(zaloWebReturnKey);
    if (raw == null) return null;
    storage.removeItem(zaloWebReturnKey);
    final value = jsonDecode(raw);
    if (value is! Map) return null;
    return {
      for (final entry in value.entries)
        if (entry.key is String && entry.value is String && (entry.value as String).length <= 2048)
          entry.key as String: entry.value as String,
    };
  } catch (_) {
    return null;
  }
}
