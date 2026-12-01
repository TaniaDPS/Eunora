import 'package:flutter/material.dart';

abstract final class EunoraTypography {
  static const String fontFamily = 'Inter';

  // Escala tipográfica oficial
  static const double pageTitle = 20;
  static const double sectionTitle = 16;
  static const double cardTitle = 14;
  static const double body = 14;
  static const double secondary = 13;
  static const double caption = 12;

  static const TextStyle pageTitleStyle = TextStyle(
    fontFamily: fontFamily,
    fontSize: pageTitle,
    fontWeight: FontWeight.w600,
    height: 1.2,
  );

  static const TextStyle sectionTitleStyle = TextStyle(
    fontFamily: fontFamily,
    fontSize: sectionTitle,
    fontWeight: FontWeight.w600,
    height: 1.25,
  );

  static const TextStyle cardTitleStyle = TextStyle(
    fontFamily: fontFamily,
    fontSize: cardTitle,
    fontWeight: FontWeight.w600,
    height: 1.25,
  );

  static const TextStyle bodyStyle = TextStyle(
    fontFamily: fontFamily,
    fontSize: body,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );

  static const TextStyle secondaryStyle = TextStyle(
    fontFamily: fontFamily,
    fontSize: secondary,
    fontWeight: FontWeight.w400,
    height: 1.3,
  );

  static const TextStyle captionStyle = TextStyle(
    fontFamily: fontFamily,
    fontSize: caption,
    fontWeight: FontWeight.w400,
    height: 1.25,
  );
}
