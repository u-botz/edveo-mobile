import 'package:flutter/material.dart';
import '../widgets/workspace_widgets.dart';

ThemeData buildWorkspaceTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: workspaceBlue).copyWith(
    primary: workspaceBlue,
    onPrimary: Colors.white,
    surface: Colors.white,
    onSurface: workspaceInk,
    outline: const Color(0xFFD8D9E3),
  );
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: 'EdveoSans',
    colorScheme: scheme,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return base.copyWith(
    scaffoldBackgroundColor: workspaceBackground,
    textTheme: base.textTheme.apply(
      bodyColor: workspaceInk,
      displayColor: workspaceInk,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: workspaceBackground,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      elevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: 'EdveoSans',
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: workspaceInk,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 74,
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: const Color(0xFFEDEBFC),
      elevation: 0,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: 'EdveoSans',
          fontSize: 11,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? workspaceBlue
              : const Color(0xFF666775),
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 23,
          color: states.contains(WidgetState.selected)
              ? workspaceBlue
              : const Color(0xFF666775),
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        textStyle: const TextStyle(
          fontFamily: 'EdveoSans',
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: shape,
        side: const BorderSide(color: Color(0xFFDCDDE7)),
        foregroundColor: workspaceInk,
        textStyle: const TextStyle(
          fontFamily: 'EdveoSans',
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFDCDDE7)),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: Color(0xFFE8E8EF),
      thickness: 1,
      space: 1,
    ),
  );
}
