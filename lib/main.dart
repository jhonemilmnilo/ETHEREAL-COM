import 'package:flutter/material.dart';
import 'core/theme.dart';
import 'presentation/screens/intercom_screen.dart';

void main() {
  runApp(const MotoLinkApp());
}

class MotoLinkApp extends StatelessWidget {
  const MotoLinkApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MotoLink Intercom',
      debugShowCheckedModeBanner: false,
      theme: MotoTheme.darkTheme,
      home: const IntercomScreen(),
    );
  }
}
