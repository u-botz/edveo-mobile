import 'package:flutter/material.dart';

/// Displays the supplied artwork unchanged, with a layout crop for each part.
class EdveoBrand extends StatelessWidget {
  const EdveoBrand({super.key, this.height = 30});
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Edveo',
    image: true,
    child: ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: height * 1.06,
            height: height,
            child: const _LogoCrop(symbol: true),
          ),
          SizedBox(width: height * .32),
          SizedBox(
            width: height * 2.8,
            height: height * .68,
            child: const _LogoCrop(symbol: false),
          ),
        ],
      ),
    ),
  );
}

class _LogoCrop extends StatelessWidget {
  const _LogoCrop({required this.symbol});
  final bool symbol;
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.contain,
    child: ClipRect(
      child: Align(
        widthFactor: symbol ? 503 / 1080 : 512 / 1080,
        heightFactor: symbol ? 473 / 1080 : 124 / 1080,
        alignment: symbol
            ? const Alignment(-.003, -.394)
            : const Alignment(0, .557),
        child: Image.asset(
          'assets/images/edveo-logo.png',
          width: 1080,
          height: 1080,
        ),
      ),
    ),
  );
}
