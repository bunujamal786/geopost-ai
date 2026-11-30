import 'package:flutter/material.dart';

/// Server mode (A2): shows a short text once when [notice] gets one (for
/// example a failed photo upload), then clears it. Without a notifier (demo)
/// it is just [child].
class NoticeListener extends StatefulWidget {
  const NoticeListener({super.key, required this.notice, required this.child});

  final ValueNotifier<String?>? notice;
  final Widget child;

  @override
  State<NoticeListener> createState() => _NoticeListenerState();
}

class _NoticeListenerState extends State<NoticeListener> {
  @override
  void initState() {
    super.initState();
    widget.notice?.addListener(_show);
  }

  @override
  void dispose() {
    widget.notice?.removeListener(_show);
    super.dispose();
  }

  void _show() {
    final text = widget.notice?.value;
    if (text == null || !mounted) return;
    widget.notice!.value = null;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
