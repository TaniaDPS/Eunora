import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';

import '../../auth/widgets/auth_account_widgets.dart';
import '../widgets/onboarding_progress.dart';

class EunoraOnboardingAccountChoicePage extends StatelessWidget {
  const EunoraOnboardingAccountChoicePage({
    super.key,
    this.onBack,
    required this.onCreateAccount,
    required this.onSignIn,
    required this.onContinueWithoutAccount,
  });

  final VoidCallback? onBack;
  final VoidCallback onCreateAccount;
  final VoidCallback onSignIn;
  final VoidCallback onContinueWithoutAccount;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/images/backgrounds/06_botanical_background_onboarding.png',
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxHeight < 820;
                final horizontal = constraints.maxWidth < 360 ? 18.0 : 24.0;

                return Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        key: const Key('account-choice-scroll'),
                        physics: const ClampingScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          horizontal,
                          0,
                          horizontal,
                          8,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(height: compact ? 4 : 10),
                            SizedBox(
                              height: 22,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Transform.translate(
                                      offset: const Offset(-11, 0),
                                      child: IconButton(
                                        onPressed:
                                            onBack ??
                                            () => Navigator.maybePop(context),
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(
                                          minWidth: 22,
                                          minHeight: 22,
                                        ),
                                        icon: Image.asset(
                                          'assets/icons/actions/back.png',
                                          width: 22,
                                          height: 22,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Text(
                                    'Eunora',
                                    style: EunoraTypography.cardTitleStyle
                                        .copyWith(
                                          color: EunoraAccountColors.purple,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(height: compact ? 10 : 16),
                            const Center(
                              child: EunoraOnboardingProgress(currentStep: 6),
                            ),
                            SizedBox(height: compact ? 14 : 19),
                            Text(
                              'Tu progreso puede\nacompañarte',
                              textAlign: TextAlign.center,
                              style: EunoraTypography.pageTitleStyle.copyWith(
                                color: EunoraAccountColors.title,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Puedes comenzar sin cuenta y crear una más adelante.',
                              textAlign: TextAlign.center,
                              style: EunoraTypography.bodyStyle.copyWith(
                                color: EunoraAccountColors.secondary,
                              ),
                            ),
                            SizedBox(height: compact ? 13 : 18),
                            _CloudIllustration(compact: compact),
                            SizedBox(height: compact ? 12 : 15),
                            _AccountOptionCard(
                              cardKey: const Key(
                                'account-choice-anonymous-card',
                              ),
                              onTap: onContinueWithoutAccount,
                              background: EunoraAccountColors.tealSurface,
                              border: EunoraAccountColors.tealBorder,
                              iconBackground: const Color(0xFFDDF4EC),
                              iconPath: 'assets/icons/navigation/profile.png',
                              iconColor: EunoraAccountColors.teal,
                              title: 'Seguir sin cuenta',
                              description: 'Tu progreso se guarda solo en este dispositivo.',
                            ),
                            SizedBox(height: compact ? 10 : 16),
                            _AccountOptionCard(
                              cardKey: const Key('account-choice-create'),
                              onTap: onCreateAccount,
                              background: EunoraAccountColors.purpleSurface,
                              border: EunoraAccountColors.purpleBorder,
                              iconBackground: const Color(0xFFECE7FF),
                              iconPath: 'assets/icons/status/cloud.png',
                              iconColor: EunoraAccountColors.purple,
                              title: 'Crear una cuenta',
                              description: 'Respalda tu progreso y accede desde otros dispositivos.',
                            ),
                            SizedBox(height: compact ? 12 : 15),
                            Center(
                              child: TextButton(
                                key: const Key('account-choice-existing'),
                                onPressed: onSignIn,
                                style: TextButton.styleFrom(
                                  foregroundColor: EunoraAccountColors.purple,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  textStyle: EunoraTypography.cardTitleStyle,
                                ),
                                child: const Text('Ya tengo una cuenta'),
                              ),
                            ),
                            SizedBox(height: compact ? 8 : 16),
                            Text(
                              'Los textos privados permanecen en tu dispositivo.',
                              textAlign: TextAlign.center,
                              style: EunoraTypography.captionStyle.copyWith(
                                color: EunoraAccountColors.secondary,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Puedes cambiar esta decisión más adelante desde Perfil.',
                              textAlign: TextAlign.center,
                              style: EunoraTypography.captionStyle.copyWith(
                                color: EunoraAccountColors.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontal,
                        8,
                        horizontal,
                        compact ? 12 : 20,
                      ),
                      child: EunoraAccountPrimaryButton(
                        label: 'Comenzar sin cuenta',
                        buttonKey: const Key('account-choice-anonymous'),
                        onPressed: onContinueWithoutAccount,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CloudIllustration extends StatelessWidget {
  const _CloudIllustration({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: compact ? 74 : 97,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Image.asset(
            'assets/images/backgrounds/aura_background_icon.png',
            width: compact ? 76 : 100,
            height: compact ? 74 : 97,
            filterQuality: FilterQuality.high,
          ),
          Image.asset(
            'assets/icons/status/cloud.png',
            width: compact ? 42 : 55,
            height: compact ? 40 : 52,
            filterQuality: FilterQuality.high,
          ),
        ],
      ),
    );
  }
}

class _AccountOptionCard extends StatelessWidget {
  const _AccountOptionCard({
    required this.cardKey,
    required this.onTap,
    required this.background,
    required this.border,
    required this.iconBackground,
    required this.iconPath,
    required this.iconColor,
    required this.title,
    required this.description,
  });

  final Key cardKey;
  final VoidCallback onTap;
  final Color background;
  final Color border;
  final Color iconBackground;
  final String iconPath;
  final Color iconColor;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: cardKey,
      color: background,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: border),
        borderRadius: BorderRadius.circular(18),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 88),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: iconBackground,
                    shape: BoxShape.circle,
                  ),
                  child: Image.asset(
                    iconPath,
                    fit: BoxFit.contain,
                    color: iconColor,
                    colorBlendMode: BlendMode.srcIn,
                    filterQuality: FilterQuality.high,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: EunoraTypography.cardTitleStyle.copyWith(
                          color: EunoraAccountColors.title,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        description,
                        style: EunoraTypography.captionStyle.copyWith(
                          color: Color(0xFF5F708F),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
