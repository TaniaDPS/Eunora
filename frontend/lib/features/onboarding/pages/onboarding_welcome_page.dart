import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';

import '../widgets/onboarding_progress.dart';

/// Frame 00.1 de Figma: bienvenida del onboarding.
///
/// La estructura usa Column, Expanded y LayoutBuilder en vez de un lienzo
/// fijo. Por eso el contenido se ajusta al espacio real del teléfono y no
/// necesita desplazamiento en pantallas normales.
class EunoraOnboardingWelcomePage extends StatelessWidget {
  const EunoraOnboardingWelcomePage({super.key, this.onFinished});

  final void Function(BuildContext context)? onFinished;

  static const _purple = Color(0xFF8A78C7);
  static const _titleColor = Color(0xFF26385A);
  static const _secondaryColor = Color(0xFF7C879A);

  void _finish(BuildContext context) => onFinished?.call(context);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Es el IMAGE fill del frame 00.1 de Figma: ocupa toda la pantalla.
          Image.asset(
            'assets/images/backgrounds/06_botanical_background_onboarding_welcome.png',
            fit: BoxFit.fill,
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxHeight < 820;
                final artworkSize = math.min(
                  280.0,
                  math.max(120.0, constraints.maxHeight - 420),
                );
                final horizontalPadding = math
                    .min(32.0, math.max(16.0, constraints.maxWidth * 0.067))
                    .toDouble();

                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                  child: Column(
                    children: [
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, bodyConstraints) =>
                              SingleChildScrollView(
                                key: const Key('welcome-scroll'),
                                physics: const ClampingScrollPhysics(),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: bodyConstraints.maxHeight,
                                  ),
                                  child: Column(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceEvenly,
                                    children: [
                                      SizedBox(height: compact ? 8 : 20),
                                      const EunoraOnboardingProgress(
                                        currentStep: 1,
                                      ),
                                      SizedBox(height: compact ? 12 : 20),
                                      Text(
                                        'PRIMERA VEZ EN EUNORA',
                                        textAlign: TextAlign.center,
                                        style: EunoraTypography.captionStyle
                                            .copyWith(
                                              color: _purple,
                                              fontWeight: FontWeight.w600,
                                              letterSpacing: 0.1,
                                            ),
                                      ),
                                      SizedBox(height: compact ? 16 : 20),
                                      Center(
                                        child: SizedBox.square(
                                          dimension: math.min(
                                            artworkSize,
                                            constraints.maxWidth -
                                                2 * horizontalPadding,
                                          ),
                                          child: const _OnboardingArtwork(),
                                        ),
                                      ),
                                      SizedBox(height: compact ? 4 : 6),
                                      SizedBox(
                                        width: 306,
                                        child: Text(
                                          'Vuelve a lo que importa para ti.',
                                          textAlign: TextAlign.center,
                                          style: EunoraTypography.pageTitleStyle
                                              .copyWith(
                                                color: _titleColor,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ),
                                      SizedBox(height: compact ? 10 : 16),
                                      SizedBox(
                                        width: 262,
                                        child: Text(
                                          'Eunora te ayuda a observar tu día, entender lo que necesitas y elegir con más intención',
                                          textAlign: TextAlign.center,
                                          style: EunoraTypography
                                              .sectionTitleStyle
                                              .copyWith(
                                                color: _secondaryColor,
                                                fontWeight: FontWeight.w400,
                                              ),
                                        ),
                                      ),
                                      SizedBox(height: compact ? 10 : 16),
                                      Container(
                                        width: 38,
                                        height: 2,
                                        decoration: BoxDecoration(
                                          color: _secondaryColor.withValues(
                                            alpha: 0.45,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            2,
                                          ),
                                        ),
                                      ),
                                      SizedBox(height: compact ? 10 : 14),
                                      Text(
                                        'Sin juicios. A tu ritmo.',
                                        textAlign: TextAlign.center,
                                        style: EunoraTypography
                                            .sectionTitleStyle
                                            .copyWith(
                                              color: _secondaryColor,
                                              fontWeight: FontWeight.w400,
                                            ),
                                      ),
                                      const SizedBox(height: 8),
                                    ],
                                  ),
                                ),
                              ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          onPressed: () => _finish(context),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _purple,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                            textStyle: EunoraTypography.cardTitleStyle,
                          ),
                          child: const Text('Comenzar'),
                        ),
                      ),
                      SizedBox(height: compact ? 12 : 20),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Composición de las ilustraciones complejas del frame.
class _OnboardingArtwork extends StatelessWidget {
  const _OnboardingArtwork();

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        FractionallySizedBox(
          widthFactor: 0.77,
          heightFactor: 0.77,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              color: Color(0xFFF0EBFF),
              shape: BoxShape.circle,
            ),
          ),
        ),
        Positioned.fill(
          child: Image.asset(
            'assets/images/ilustration/frame_mint.png',
            fit: BoxFit.contain,
          ),
        ),
        FractionallySizedBox(
          widthFactor: 0.64,
          heightFactor: 0.64,
          child: Image.asset(
            'assets/images/ilustration/eunora.png',
            fit: BoxFit.contain,
          ),
        ),
      ],
    );
  }
}
