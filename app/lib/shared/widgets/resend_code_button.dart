import 'dart:async';

import 'package:flutter/material.dart';

import 'package:kharis_app/ui/components/components.dart';

/// How long "Resend code" stays disabled after a code is sent. The API sends
/// at most one code a minute; asking sooner reports success but sends
/// nothing.
const Duration kResendCooldown = Duration(seconds: 60);

/// "Resend code", disabled for [cooldown] after each send, with the seconds
/// left shown in place of the label. Used by email verification and forgot
/// password.
class ResendCodeButton extends StatefulWidget {
  const ResendCodeButton({
    super.key,
    required this.onResend,
    this.coolingDownAtStart = false,
    this.cooldown = kResendCooldown,
    this.label = 'Resend code',
  });

  /// Sends a new code. Returns whether one was sent (or asked for too soon),
  /// which starts the cooldown; false leaves the button enabled to retry.
  final Future<bool> Function() onResend;

  /// True when a code was sent just before this button appeared (sign-up,
  /// or the forgot-password email step).
  final bool coolingDownAtStart;
  final Duration cooldown;
  final String label;

  @override
  State<ResendCodeButton> createState() => _ResendCodeButtonState();
}

class _ResendCodeButtonState extends State<ResendCodeButton> {
  Timer? _timer;
  int _secondsLeft = 0;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    if (widget.coolingDownAtStart) _startCooldown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _secondsLeft = widget.cooldown.inSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => _secondsLeft--);
      if (_secondsLeft <= 0) timer.cancel();
    });
  }

  Future<void> _resend() async {
    setState(() => _sending = true);
    var sent = false;
    try {
      sent = await widget.onResend();
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        if (sent) _startCooldown();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _secondsLeft > 0;
    final label = waiting
        ? '${widget.label} in ${_clock(_secondsLeft)}'
        : widget.label;
    return KTextLink(
      key: const ValueKey('resend-code'),
      label: label,
      onTap: waiting || _sending ? null : _resend,
    );
  }

  static String _clock(int seconds) =>
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}
