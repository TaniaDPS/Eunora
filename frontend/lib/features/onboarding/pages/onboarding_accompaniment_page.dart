import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../core/theme/eunora_tokens.dart';

import '../widgets/onboarding_progress.dart';

enum EunoraSuggestionFrequency { frequent, balanced, calm }

enum EunoraCareIntention { focus, appTime, sleep, emotions, goals }

class EunoraAccompanimentPreferences {
  const EunoraAccompanimentPreferences({
    required this.frequency,
    required this.intention,
    required this.emotionLoggingEnabled,
  });

  final EunoraSuggestionFrequency frequency;
  final EunoraCareIntention intention;
  final bool emotionLoggingEnabled;
}

typedef EunoraAccompanimentFinished = void Function(
  BuildContext context,
  EunoraAccompanimentPreferences preferences,
);

typedef EunoraAccompanimentChanged = void Function(
  EunoraAccompanimentPreferences preferences,
);

class EunoraOnboardingAccompanimentPage extends StatefulWidget {
  const EunoraOnboardingAccompanimentPage({
    super.key,
    this.onFinished,
    this.onBack,
    this.onPreferencesChanged,
    this.showEmotionLogging = true,
    this.confirmation,
    this.onConfirm,
    this.confirmationBusy = false,
  });

  final EunoraAccompanimentFinished? onFinished;
  final VoidCallback? onBack;
  final EunoraAccompanimentChanged? onPreferencesChanged;
  final bool showEmotionLogging;
  final Widget? confirmation;
  final VoidCallback? onConfirm;
  final bool confirmationBusy;

  static const purple = Color(0xFF8A78C7);
  static const title = Color(0xFF26385A);
  static const secondary = Color(0xFF7C879A);
  static const assetPath = 'assets/';

  @override
  State<EunoraOnboardingAccompanimentPage> createState() =>
      _EunoraOnboardingAccompanimentPageState();
}

class _EunoraOnboardingAccompanimentPageState
    extends State<EunoraOnboardingAccompanimentPage> {
  EunoraSuggestionFrequency _frequency = EunoraSuggestionFrequency.balanced;
  EunoraCareIntention _intention = EunoraCareIntention.focus;
  bool _emotionLoggingEnabled = true;

  EunoraAccompanimentPreferences get _preferences =>
      EunoraAccompanimentPreferences(
        frequency: _frequency,
        intention: _intention,
        emotionLoggingEnabled: _emotionLoggingEnabled,
      );

  void _selectFrequency(EunoraSuggestionFrequency value) {
    if (_frequency == value) return;
    setState(() => _frequency = value);
    widget.onPreferencesChanged?.call(_preferences);
  }

  void _selectIntention(EunoraCareIntention value) {
    if (_intention == value) return;
    setState(() => _intention = value);
    widget.onPreferencesChanged?.call(_preferences);
  }

  void _toggleEmotionLogging() {
    setState(() => _emotionLoggingEnabled = !_emotionLoggingEnabled);
    widget.onPreferencesChanged?.call(_preferences);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/images/backgrounds/06_botanical_background_onboarding.png',
            fit: BoxFit.cover,
            alignment: Alignment.center,
            filterQuality: FilterQuality.high,
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxHeight < 700;
                final horizontalPadding = constraints.maxWidth < 360
                    ? 18.0
                    : 24.0;
                final footerBottom = compact ? 38.0 : 50.0;
                final contentBottomPadding = footerBottom + 48 + 20;

                return Stack(
                  children: [
                    SingleChildScrollView(
                      physics: const ClampingScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        compact ? 4 : 10,
                        horizontalPadding,
                        contentBottomPadding,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Header(onBack: widget.onBack),
                          SizedBox(height: compact ? 9 : 16),
                          Center(
                            child: EunoraOnboardingProgress(
                              currentStep: widget.confirmation == null ? 4 : 5,
                            ),
                          ),
                          SizedBox(height: compact ? 24 : 36),
                          SizedBox(
                            width: double.infinity,
                            child: Text(
                              widget.confirmation != null
                                  ? 'Tus elecciones'
                                  : '¿Cómo quieres que te\nacompañe?',
                              textAlign: TextAlign.center,
                              style: EunoraTypography.pageTitleStyle.copyWith(
                                color: EunoraOnboardingAccompanimentPage.title,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          SizedBox(height: compact ? 8 : 12),
                          SizedBox(
                            width: double.infinity,
                            child: Text(
                              widget.confirmation != null
                                  ? 'Tú eliges qué compartir con Eunora.'
                                  : 'Elige la frecuencia y una intención: la dirección '
                                        'que quieres cuidar. Podrás cambiarla más adelante.',
                              textAlign: TextAlign.center,
                              style: EunoraTypography.bodyStyle.copyWith(
                                color:
                                    EunoraOnboardingAccompanimentPage.secondary,
                              ),
                            ),
                          ),
                          SizedBox(height: compact ? 14 : 28),
                          if (widget.confirmation != null)
                            widget.confirmation!
                          else ...[
                            const _SectionTitle('Frecuencia de sugerencias'),
                            SizedBox(height: compact ? 8 : 14),
                            _FrequencyCard(
                              key: const Key('frequency-frequent'),
                              value: EunoraSuggestionFrequency.frequent,
                              selected:
                                  _frequency ==
                                  EunoraSuggestionFrequency.frequent,
                              title: 'Más frecuente',
                              subtitle: 'Varias veces al día',
                              iconPath: 'assets/icons/decorative/sparkles.png',
                              iconColor: EunoraTokens.purple600,
                              iconBackground: const Color(0xFFEEE9FF),
                              onPressed: _selectFrequency,
                              compact: compact,
                            ),
                            SizedBox(height: compact ? 7 : 12),
                            _FrequencyCard(
                              key: const Key('frequency-balanced'),
                              value: EunoraSuggestionFrequency.balanced,
                              selected:
                                  _frequency ==
                                  EunoraSuggestionFrequency.balanced,
                              title: 'Equilibrada',
                              subtitle: 'Unas pocas veces al día',
                              iconPath: 'assets/icons/decorative/heart.png',
                              iconColor: EunoraTokens.purple600,
                              iconBackground: const Color(0xFFEEE9FF),
                              onPressed: _selectFrequency,
                              compact: compact,
                            ),
                            SizedBox(height: compact ? 7 : 12),
                            _FrequencyCard(
                              key: const Key('frequency-calm'),
                              value: EunoraSuggestionFrequency.calm,
                              selected:
                                  _frequency == EunoraSuggestionFrequency.calm,
                              title: 'Más tranquila',
                              subtitle: 'Solo cuando sea importante',
                              iconPath: 'assets/icons/decorative/leaf.png',
                              iconColor: EunoraTokens.purple600,
                              iconBackground: const Color(0xFFEEE9FF),
                              onPressed: _selectFrequency,
                              compact: compact,
                            ),
                            SizedBox(height: compact ? 14 : 26),
                            const _SectionTitle(
                              'Tu intención: ¿qué quieres cuidar primero?',
                            ),
                            SizedBox(height: compact ? 8 : 14),
                            _IntentionPicker(
                              selected: _intention,
                              onSelected: _selectIntention,
                            ),
                            SizedBox(height: compact ? 13 : 26),
                            if (widget.showEmotionLogging)
                              _EmotionLoggingCard(
                                enabled: _emotionLoggingEnabled,
                                compact: compact,
                                onPressed: _toggleEmotionLogging,
                              ),
                            if (!widget.showEmotionLogging)
                              const Text(
                                'El registro emocional y su almacenamiento se configurarán por separado cuando estén disponibles.',
                              ),
                          ],
                        ],
                      ),
                    ),
                    Positioned(
                      left: horizontalPadding,
                      right: horizontalPadding,
                      bottom: footerBottom,
                      child: SizedBox(
                        key: const Key('accompaniment-continue-button'),
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          key: widget.confirmation == null
                              ? null
                              : const Key('settings-save'),
                          onPressed: widget.confirmation != null
                              ? widget.confirmationBusy
                                    ? null
                                    : widget.onConfirm
                              : () => widget.onFinished?.call(
                                  context,
                                  _preferences,
                                ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor:
                                EunoraOnboardingAccompanimentPage.purple,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                            textStyle: EunoraTypography.cardTitleStyle,
                          ),
                          child: Text(
                            widget.confirmation != null
                                ? widget.confirmationBusy
                                      ? 'Guardando…'
                                      : 'Guardar y comenzar'
                                : 'Continuar',
                          ),
                        ),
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

class _Header extends StatelessWidget {
  const _Header({required this.onBack});

  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 22,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Transform.translate(
              offset: const Offset(-10, 0),
              child: IconButton(
                key: const Key('accompaniment-back-button'),
                onPressed: onBack,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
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
            style: EunoraTypography.cardTitleStyle.copyWith(
              color: EunoraOnboardingAccompanimentPage.purple,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: EunoraTypography.cardTitleStyle.copyWith(
        color: EunoraOnboardingAccompanimentPage.title,
      ),
    );
  }
}

class _FrequencyCard extends StatelessWidget {
  const _FrequencyCard({
    super.key,
    required this.value,
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.iconPath,
    required this.iconColor,
    required this.iconBackground,
    required this.onPressed,
    required this.compact,
  });

  final EunoraSuggestionFrequency value;
  final bool selected;
  final String title;
  final String subtitle;
  final String iconPath;
  final Color iconColor;
  final Color iconBackground;
  final ValueChanged<EunoraSuggestionFrequency> onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '$title. $subtitle',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        constraints: compact
            ? const BoxConstraints(minHeight: 58)
            : const BoxConstraints.tightFor(height: 62),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFF7F5FF) : Colors.white,
          border: Border.all(
            color: selected ? const Color(0xFFC8BFFF) : const Color(0xFFDDE2E8),
          ),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onPressed(value),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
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
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: EunoraTypography.cardTitleStyle.copyWith(
                            color: EunoraOnboardingAccompanimentPage.title,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: EunoraTypography.captionStyle.copyWith(
                            color: EunoraOnboardingAccompanimentPage.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _SelectionRadio(selected: selected),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectionRadio extends StatelessWidget {
  const _SelectionRadio({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 16,
      height: 16,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(
          color: selected
              ? EunoraOnboardingAccompanimentPage.purple
              : const Color(0xFFB7BFCC),
          width: selected ? 1.5 : 1,
        ),
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: selected ? 8 : 0,
        height: selected ? 8 : 0,
        decoration: const BoxDecoration(
          color: EunoraOnboardingAccompanimentPage.purple,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class _IntentionPicker extends StatelessWidget {
  const _IntentionPicker({required this.selected, required this.onSelected});

  final EunoraCareIntention selected;
  final ValueChanged<EunoraCareIntention> onSelected;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 7,
        children: [
          _IntentionChip(
            key: const Key('intention-focus'),
            value: EunoraCareIntention.focus,
            label: 'Enfoque',
            width: 86,
            background: const Color(0xFFBFEDDD),
            foreground: const Color(0xFF176B66),
            selected: selected == EunoraCareIntention.focus,
            onPressed: onSelected,
          ),
          _IntentionChip(
            key: const Key('intention-appTime'),
            value: EunoraCareIntention.appTime,
            label: 'Tiempo en apps',
            width: 126,
            background: const Color(0xFFDDEBFC),
            foreground: const Color(0xFF587BB4),
            selected: selected == EunoraCareIntention.appTime,
            onPressed: onSelected,
          ),
          _IntentionChip(
            key: const Key('intention-sleep'),
            value: EunoraCareIntention.sleep,
            label: 'Sueño',
            width: 86,
            background: const Color(0xFFE8E1FF),
            foreground: const Color(0xFF7563B9),
            selected: selected == EunoraCareIntention.sleep,
            onPressed: onSelected,
          ),
          _IntentionChip(
            key: const Key('intention-emotions'),
            value: EunoraCareIntention.emotions,
            label: 'Emociones',
            width: 102,
            background: const Color(0xFFF8DCE4),
            foreground: const Color(0xFFA65F73),
            selected: selected == EunoraCareIntention.emotions,
            onPressed: onSelected,
          ),
          _IntentionChip(
            key: const Key('intention-goals'),
            value: EunoraCareIntention.goals,
            label: 'Objetivos',
            width: 86,
            background: const Color(0xFFFFEFCF),
            foreground: const Color(0xFFA97731),
            selected: selected == EunoraCareIntention.goals,
            onPressed: onSelected,
          ),
        ],
      ),
    );
  }
}

class _IntentionChip extends StatelessWidget {
  const _IntentionChip({
    super.key,
    required this.value,
    required this.label,
    required this.width,
    required this.background,
    required this.foreground,
    required this.selected,
    required this.onPressed,
  });

  final EunoraCareIntention value;
  final String label;
  final double width;
  final Color background;
  final Color foreground;
  final bool selected;
  final ValueChanged<EunoraCareIntention> onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: 'Intención $label',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: width,
        height: 30,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? foreground : Colors.transparent,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onPressed(value),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                style: EunoraTypography.captionStyle.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmotionLoggingCard extends StatelessWidget {
  const _EmotionLoggingCard({
    required this.enabled,
    required this.compact,
    required this.onPressed,
  });

  final bool enabled;
  final bool compact;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      toggled: enabled,
      label: 'Registro emocional diario',
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: Color(0xFFDDE2E8)),
          borderRadius: BorderRadius.circular(18),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('emotion-toggle'),
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: compact ? 70 : 76),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Registro emocional diario',
                          style: EunoraTypography.cardTitleStyle.copyWith(
                            color: EunoraOnboardingAccompanimentPage.title,
                          ),
                        ),
                        SizedBox(height: 6),
                        Text(
                          'Una pausa breve para reconocer cómo te sientes.',
                          maxLines: 2,
                          style: EunoraTypography.captionStyle.copyWith(
                            color: EunoraOnboardingAccompanimentPage.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  _EmotionSwitch(enabled: enabled),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmotionSwitch extends StatelessWidget {
  const _EmotionSwitch({required this.enabled});

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 40,
      height: 22,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: enabled ? const Color(0xFFC9869B) : const Color(0xFFD6DAE1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 180),
        alignment: enabled ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 16,
          height: 16,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}
