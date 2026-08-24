import 'package:flutter/material.dart';

class RouterStatusIndicator extends StatelessWidget {
  const RouterStatusIndicator({required this.connected, super.key});

  final bool connected;

  @override
  Widget build(BuildContext context) {
    final label = connected ? 'Router connected' : 'Router unavailable';
    final color = connected ? Colors.green.shade600 : Colors.red.shade600;

    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        container: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        ),
      ),
    );
  }
}
