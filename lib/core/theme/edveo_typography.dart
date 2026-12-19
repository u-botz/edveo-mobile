import 'package:flutter/material.dart';
import 'edveo_colors.dart';

abstract final class EdveoTypography {
  static TextStyle get logoWordmark => TextStyle(
    fontFamily: 'EdveoSans',
    fontSize: 17,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    color: EdveoColors.textPrimary,
  );

  static TextStyle get logoTagline => TextStyle(
    fontFamily: 'EdveoSans',
    fontSize: 11.5,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.4,
    color: EdveoColors.textSecondary,
  );

  static TextStyle get screenH1 => TextStyle(
    fontFamily: 'EdveoSans',
    fontSize: 24,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    color: EdveoColors.textPrimary,
  );

  static TextStyle get screenSub => TextStyle(
    fontFamily: 'EdveoSans',
    fontSize: 13.5,
    fontWeight: FontWeight.w400,
    color: EdveoColors.textSecondary,
  );

  static TextStyle get sectionEyebrow => TextStyle(
    fontFamily: 'EdveoSans',
    fontSize: 11,
    fontWeight: FontWeight.w600,
    letterSpacing: 1.0,
    color: EdveoColors.textFaint,
  );

  static TextStyle get inputValue => TextStyle(
    fontFamily: 'EdveoSans',
    fontSize: 15,
    fontWeight: FontWeight.w400,
    color: EdveoColors.textPrimary,
  );

  static TextStyle get inputPlaceholder => TextStyle(
    fontFamily: 'EdveoSans',
    fontSize: 15,
    fontWeight: FontWeight.w400,
    color: EdveoColors.textSecondary,
  );

  static TextStyle get cardTitle => TextStyle(
    fontFamily: 'EdveoSans',
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: EdveoColors.textPrimary,
  );

  static TextStyle get cardMeta => TextStyle(
    fontFamily: 'EdveoSans',
    fontSize: 12.5,
    fontWeight: FontWeight.w400,
    color: EdveoColors.textSecondary,
  );

  static TextStyle get avatarInitials => TextStyle(
    fontFamily: 'EdveoSans',
    fontSize: 14,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.3,
    color: Colors.white,
  );

  static TextStyle get footerText => TextStyle(
    fontFamily: 'EdveoSans',
    fontSize: 13,
    fontWeight: FontWeight.w400,
    color: EdveoColors.textSecondary,
  );

  static TextStyle get footerLink => TextStyle(
    fontFamily: 'EdveoSans',
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: EdveoColors.textLink,
  );
}
