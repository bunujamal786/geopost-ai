import 'package:flutter/material.dart';

import '../../app/session.dart';
import '../../data/delivery_repository.dart';
import '../../data/demo_data.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';

/// Why "Call resident" is off for [job], or null when a call may be asked
/// for (r7): the parcel must be assigned to this partner (every job in the
/// list is), still open, and the resident must have allowed calls. In the
/// demo the resident's own house (Rose Cottage) follows this phone's
/// Settings > Allow calls while that resident is signed in; the backend
/// links them later.
String? callBlockedReason(DeliveryJob job, AppSession session) {
  if (job.status == JobStatus.done) return CallCopy.completed;
  if (!job.isOpen) return CallCopy.notOpen;
  final allowed = job.houseId == demoHouse.houseId && session.registered
      ? session.callsAllowed
      : job.residentAllowsCalls;
  return allowed ? null : CallCopy.notAllowed;
}

abstract final class CallCopy {
  static const notAllowed = 'Resident has not allowed calls';
  static const completed = 'Delivery completed';
  static const notOpen = 'This parcel is not open';
  static const hidden = 'Both numbers stay hidden.';

  /// "Call Sameera?"
  static String title(DeliveryJob job) {
    final first = job.residentName.trim().split(RegExp(r'\s+')).first;
    return first.isEmpty ? 'Call the resident?' : 'Call $first?';
  }
}

/// "Call resident" for the delivery partner. Never shows a number and never
/// opens the phone dialer: the call is requested from [calls] (masked
/// calling on the server later; demo: a message and an access-log entry).
class CallResidentButton extends StatelessWidget {
  const CallResidentButton({
    super.key,
    required this.job,
    required this.session,
    required this.calls,
    this.dark = false,
  });

  final DeliveryJob job;
  final AppSession session;
  final CallService calls;

  /// Black-on-white style for Last 50 metres.
  final bool dark;

  Future<void> _confirm(BuildContext context) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(GeoSizes.screenGutter, 0, GeoSizes.screenGutter, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(CallCopy.title(job), style: GeoText.headline.copyWith(fontSize: 28)),
              ),
              const SizedBox(height: 6),
              Text(CallCopy.hidden, style: GeoText.body.copyWith(fontSize: 16)),
              const SizedBox(height: 16),
              PrimaryPillButton(
                label: 'Call',
                icon: Icons.call_outlined,
                onPressed: () => Navigator.of(c).pop(true),
              ),
              const SizedBox(height: 12),
              OutlinePillButton(label: 'Cancel', onPressed: () => Navigator.of(c).pop(false)),
            ],
          ),
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await calls.requestCall(job);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(calls.isDemo ? DemoCallService.demoMessage : 'Call requested. Your phone will ring.')),
      );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final reason = callBlockedReason(job, session);
        final fg = dark ? Colors.black : GeoColors.ink;
        return Semantics(
          button: true,
          enabled: reason == null,
          label: reason == null ? 'Call resident. ${CallCopy.hidden}' : 'Call resident. $reason',
          excludeSemantics: true,
          onTap: reason == null ? () => _confirm(context) : null,
          child: Column(
            children: [
              OutlinedButton.icon(
                key: const ValueKey('call-resident'),
                onPressed: reason == null ? () => _confirm(context) : null,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  shape: const StadiumBorder(),
                  foregroundColor: fg,
                  side: reason == null ? BorderSide(color: fg, width: 1.5) : null,
                ),
                icon: const Icon(Icons.call_outlined),
                label: const Text('Call resident'),
              ),
              if (reason != null) ...[
                const SizedBox(height: 4),
                Text(reason, key: const ValueKey('call-reason'), textAlign: TextAlign.center, style: GeoText.note),
              ],
            ],
          ),
        );
      },
    );
  }
}
