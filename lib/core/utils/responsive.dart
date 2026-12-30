import 'package:flutter/material.dart';

/// Standard Material 3 window size classes.
enum ScreenSizeClass { compact, medium, expanded, large }

/// Centralized responsive layout and scaling utilities for Isai.
///
/// Use this instead of ad-hoc `MediaQuery.of(context).size.width` checks so
/// breakpoints, grid column counts, padding, and text scaling stay consistent
/// across every screen (phone, foldable, tablet, desktop).
class Responsive {
  Responsive._();

  // Breakpoints (logical pixels) aligned with Material 3 window size classes.
  static const double compactMax = 599;
  static const double mediumMin = 600;
  static const double wideMin = 720;
  static const double expandedMin = 840;
  static const double largeMin = 1200;

  // Content width constraint for wide desktop / tablet layouts.
  static const double maxContentWidth = 1200;

  /// Returns the current [ScreenSizeClass] for [width].
  static ScreenSizeClass sizeClassForWidth(double width) {
    if (width >= largeMin) return ScreenSizeClass.large;
    if (width >= expandedMin) return ScreenSizeClass.expanded;
    if (width >= mediumMin) return ScreenSizeClass.medium;
    return ScreenSizeClass.compact;
  }

  /// Returns the current [ScreenSizeClass] from [BuildContext].
  static ScreenSizeClass sizeClass(BuildContext context) =>
      sizeClassForWidth(MediaQuery.sizeOf(context).width);

  static bool isCompact(BuildContext context) =>
      MediaQuery.sizeOf(context).width < mediumMin;

  static bool isMedium(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return w >= mediumMin && w < expandedMin;
  }

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= wideMin;

  static bool isExpanded(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= expandedMin;

  static bool isLarge(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= largeMin;

  /// Consistent grid column count based on [width] (or [context] width).
  static int gridCrossAxisCountForWidth(
    double width, {
    int compact = 2,
    int medium = 3,
    int expanded = 4,
    int large = 5,
    int extraLarge = 6,
  }) {
    if (width >= 1400) return extraLarge;
    if (width >= largeMin) return large;
    if (width >= expandedMin) return expanded;
    if (width >= mediumMin) return medium;
    return compact;
  }

  /// Consistent grid column count from [BuildContext].
  static int gridCrossAxisCount(
    BuildContext context, {
    int compact = 2,
    int medium = 3,
    int expanded = 4,
    int large = 5,
    int extraLarge = 6,
  }) =>
      gridCrossAxisCountForWidth(
        MediaQuery.sizeOf(context).width,
        compact: compact,
        medium: medium,
        expanded: expanded,
        large: large,
        extraLarge: extraLarge,
      );

  /// Standard horizontal page padding scaled by screen width.
  static double horizontalPadding(BuildContext context) {
    switch (sizeClass(context)) {
      case ScreenSizeClass.compact:
        return 16;
      case ScreenSizeClass.medium:
        return 24;
      case ScreenSizeClass.expanded:
      case ScreenSizeClass.large:
        return 32;
    }
  }

  /// Standard [EdgeInsets] horizontal padding scaled by screen width.
  static EdgeInsets pagePadding(BuildContext context, {double vertical = 0}) =>
      EdgeInsets.symmetric(
        horizontal: horizontalPadding(context),
        vertical: vertical,
      );

  /// Computes a modal/sheet height as a fraction of viewport height with safe bounds.
  static double sheetHeight(
    BuildContext context,
    double fraction, {
    double min = 280,
    double max = 820,
  }) {
    final h = MediaQuery.sizeOf(context).height;
    return (h * fraction).clamp(min, max);
  }

  /// Clamps the OS [TextScaler] to prevent extreme system font sizes from
  /// overflowing cards, chips, bottom bars, and player controls.
  static TextScaler clampedTextScaler(
    BuildContext context, {
    double minScaleFactor = 0.85,
    double maxScaleFactor = 1.25,
  }) =>
      MediaQuery.textScalerOf(context).clamp(
        minScaleFactor: minScaleFactor,
        maxScaleFactor: maxScaleFactor,
      );

  /// Centers [child] and caps its maximum width on very wide displays.
  static Widget constrainWidth(
    Widget child, {
    double maxWidth = maxContentWidth,
  }) =>
      Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: child,
        ),
      );
}

/// Convenience getters on [BuildContext].
extension ResponsiveContext on BuildContext {
  double get screenWidth => MediaQuery.sizeOf(this).width;
  double get screenHeight => MediaQuery.sizeOf(this).height;
  ScreenSizeClass get screenSizeClass => Responsive.sizeClass(this);
  bool get isCompactScreen => Responsive.isCompact(this);
  bool get isWideScreen => Responsive.isWide(this);
  bool get isExpandedScreen => Responsive.isExpanded(this);
  double get horizontalPadding => Responsive.horizontalPadding(this);
}
