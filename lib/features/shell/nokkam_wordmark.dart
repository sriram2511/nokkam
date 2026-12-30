import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';

class NokkamWordmark extends StatelessWidget {
  const NokkamWordmark({super.key, this.size = 16});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Text(
      'NOKKAM',
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        fontSize: size,
        letterSpacing: size * 0.16,
        fontWeight: FontWeight.w700,
        color: context.palette.textPrimary,
      ),
    );
  }
}
