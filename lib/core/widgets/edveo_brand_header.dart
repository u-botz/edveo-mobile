import 'package:flutter/material.dart';
import 'edveo_brand.dart';

class EdveoBrandHeader extends StatelessWidget {
  const EdveoBrandHeader({super.key});
  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.fromLTRB(24, 16, 24, 32),
    child: Column(
      children: [
        EdveoBrand(height: 32),
        SizedBox(height: 14),
        Text(
          'Learn with creators you love',
          style: TextStyle(fontSize: 13, color: Color(0xFF686978)),
        ),
      ],
    ),
  );
}
