import 'package:flutter/material.dart';

class RecordButton extends StatelessWidget {
  const RecordButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: SizedBox(
        width: double.infinity,
        height: 44,
        child: FilledButton(onPressed: onPressed, child: const Text('记录热量')),
      ),
    );
  }
}
