import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class MotoTheme {
  static const Color background = Color(0xFF000000);
  static const Color surface = Color(0xFF121212);
  static const Color glassSurface = Color(0x1AFFFFFF);
  static const Color glassBorder = Color(0x26FFFFFF);
  
  static const Color neonGreen = Color(0xFF00FF66);
  static const Color neonCyan = Color(0xFF00E5FF);
  static const Color textMuted = Color(0x99FFFFFF);
  
  static ThemeData get darkTheme {
    return ThemeData.dark().copyWith(
      scaffoldBackgroundColor: background,
      colorScheme: const ColorScheme.dark(
        primary: neonGreen,
        secondary: neonCyan,
        surface: surface,
      ),
      textTheme: TextTheme(
        displayLarge: GoogleFonts.orbitron(
          fontSize: 32,
          fontWeight: FontWeight.w900,
          fontStyle: FontStyle.italic,
          color: Colors.white,
        ),
        titleMedium: GoogleFonts.orbitron(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: neonGreen,
        ),
        bodyLarge: GoogleFonts.inter(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
        bodyMedium: GoogleFonts.shareTechMono(
          fontSize: 14,
          color: neonCyan,
        ),
      ),
    );
  }
}
