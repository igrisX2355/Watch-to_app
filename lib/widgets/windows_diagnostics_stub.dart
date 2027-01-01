import 'package:flutter/widgets.dart';

class WindowsDiagnosticsOverlay extends StatelessWidget {
  const WindowsDiagnosticsOverlay({
    super.key,
    required this.child,
    required Object media,
    required bool Function() canTestPlayback,
    bool? enabled,
  });
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}
