import 'package:flutter/material.dart';

/// The E logbook emblem (same artwork as the launcher icon).
class AppLogo extends StatelessWidget {
  final double height;
  const AppLogo({super.key, this.height = 40});
  @override
  Widget build(BuildContext context) => Image.asset('assets/icon/logo.png', height: height, width: height, filterQuality: FilterQuality.medium);
}
