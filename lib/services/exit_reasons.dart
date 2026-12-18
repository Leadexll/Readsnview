import 'package:flutter/services.dart';

import '../core/debug_log.dart';

Future<void> logHistoricalExitReasons() async {
  const channel = MethodChannel('readsnview/system');
  try {
    final reasons = await channel.invokeListMethod<dynamic>('getHistoricalExitReasons');
    if (reasons == null || reasons.isEmpty) {
      await log.info('No historical exit reasons available (API 30+)');
      return;
    }
    for (final r in reasons) {
      if (r is Map) {
        final pid = r['pid'] ?? '?';
        final reason = r['reason'] ?? '?';
        final desc = r['description'] ?? '';
        final status = r['status'] ?? '?';
        final importance = r['importance'] ?? '?';
        final process = r['processName'] ?? '?';
        await log.info(
          'Exit reason: pid=$pid process=$process reason=$reason '
          'status=$status importance=$importance $desc',
        );
      }
    }
  } catch (e) {
    await log.warn('Could not read historical exit reasons: $e');
  }
}
