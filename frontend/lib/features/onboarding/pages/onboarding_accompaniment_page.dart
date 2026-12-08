import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../core/theme/eunora_tokens.dart';

import '../widgets/onboarding_progress.dart';
import '../../intentions/domain/intention_catalog.dart';
import '../../intentions/domain/intention_repository.dart';

enum EunoraSuggestionFrequency { frequent, balanced, calm }

enum EunoraCareIntention { focus, appTime, sleep, emotions, goals }

extension EunoraCareIntentionCatalog on EunoraCareIntention {
  String get categoryId => switch (this) {
    EunoraCareIntention.focus => 'enfoque',
    EunoraCareIntention.appTime => 'redes',
    EunoraCareIntention.sleep => 'descanso',
    EunoraCareIntention.emotions => 'bienestar',
    EunoraCareIntention.goals => 'organizacion',
  };
}

class EunoraAccompanimentPreferences {
  const EunoraAccompanimentPreferences({
    required this.frequency,
    required this.intention,
    required this.emotionLoggingEnabled,
    this.intentionTitle,
  });

  final EunoraSuggestionFrequency frequency;
  final EunoraCareIntention intention;
  final bool emotionLoggingEnabled;
  final String? intentionTitle;

  IntentionSelection? get selection => intentionTitle == null
      ? null
      : IntentionSelection(
          categoryId: intention.categoryId,
          title: intentionTitle,
        );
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
    this.initialPreferences,
    this.showEmotionLogging = true,
    this.confirmation,
    this.onConfirm,
    this.confirmationBusy = false,
    this.intentionOnly = false,
    this.intentionSaving = false,
    this.intentionError,
    this.onPreviewIntention,
    this.onDemoIntention,
    this.previewBusy = false,
  });

  final EunoraAccompanimentFinished? onFinished;
  final VoidCallback? onBack;
  final EunoraAccompanimentChanged? onPreferencesChanged;
  final EunoraAccompanimentPreferences? initialPreferences;
  final bool showEmotionLogging;
  final Widget? confirmation;
  final VoidCallback? onConfirm;
  final bool confirmationBusy;
  final bool intentionOnly;
  final bool intentionSaving;
  final String? intentionError;
  final ValueChanged<IntentionSelection>? onPreviewIntention;
  final ValueChanged<IntentionSelection>? onDemoIntention;
  final bool previewBusy;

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
  String? _intentionTitle;
  final Map<EunoraCareIntention, String> _editSelections = {};
  bool _frequencyStep = false;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    final initial = widget.initialPreferences;
    if (initial != null) {
      _frequency = initial.frequency;
      _intention = initial.intention;
      _intentionTitle = initial.intentionTitle;
      _emotionLoggingEnabled = initial.emotionLoggingEnabled;
      if (widget.intentionOnly && _intentionTitle != null) {
        _editSelections[_intention] = _intentionTitle!;
      }
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _showFrequency(bool value) {
    setState(() => _frequencyStep = value);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _back() {
    if (widget.intentionSaving) return;
    if (_frequencyStep) {
      _showFrequency(false);
    } else {
      widget.onBack?.call();
    }
  }

  void _selectStatement(String title) {
    if (widget.intentionSaving) return;
    setState(() {
      _intentionTitle = title;
      if (widget.intentionOnly) _editSelections[_intention] = title;
    });
    widget.onPreferencesChanged?.call(_preferences);
  }

  EunoraAccompanimentPreferences get _preferences =>
      EunoraAccompanimentPreferences(
        frequency: _frequency,
        intention: _intention,
        emotionLoggingEnabled: _emotionLoggingEnabled,
        intentionTitle: _intentionTitle,
      );

  void _selectFrequency(EunoraSuggestionFrequency value) {
    if (_frequency == value) return;
    setState(() => _frequency = value);
    widget.onPreferencesChanged?.call(_preferences);
  }

  void _selectIntention(EunoraCareIntention value) {
    if (_intention == value || widget.intentionSaving) return;
    setState(() {
      _intention = value;
      _intentionTitle = widget.intentionOnly ? _editSelections[value] : null;
    });
    widget.onPreferencesChanged?.call(_preferences);
  }

  void _toggleEmotionLogging() {
    setState(() => _emotionLoggingEnabled = !_emotionLoggingEnabled);
    widget.onPreferencesChanged?.call(_preferences);
  }

  @override
  Widget build(BuildContext context) {
    final area = findIntentionArea(_intention.categoryId)!;
    return PopScope(
      canPop: !_frequencyStep && !widget.intentionSaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _frequencyStep) _showFrequency(false);
      },
      child: Scaffold(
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
                  final compact = constraints.maxHeight < 820;
                  final horizontalPadding = constraints.maxWidth < 360
                      ? 18.0
                      : 24.0;
                  final confirmation = widget.confirmation != null;
                  final footerBottom = compact ? 12.0 : 20.0;

                  return Column(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          key: const Key('accompaniment-scroll'),
                          controller: _scroll,
                          physics: const ClampingScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            horizontalPadding,
                            compact ? 4 : 10,
                            horizontalPadding,
                            8,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _Header(
                                onBack: widget.confirmation != null
                                    ? widget.onBack
                                    : _back,
                              ),
                              SizedBox(
                                height: confirmation
                                    ? (compact ? 9 : 16)
                                    : (compact ? 8 : 12),
                              ),
                              if (!widget.intentionOnly)
                                Center(
                                  child: EunoraOnboardingProgress(
                                    currentStep: widget.confirmation != null
                                        ? 6
                                        : (_frequencyStep ? 5 : 4),
                                  ),
                                ),
                              SizedBox(
                                height: confirmation
                                    ? (compact ? 24 : 36)
                                    : (compact ? 14 : 25),
                              ),
                              SizedBox(
                                width: double.infinity,
                                child: Text(
                                  widget.confirmation != null
                                      ? 'Tus elecciones'
                                      : _frequencyStep
                                      ? '¿Cómo quieres que te acompañe?'
                                      : widget.intentionOnly
                                      ? 'Mi intención'
                                      : '¿Qué quieres cuidar?',
                                  textAlign: TextAlign.center,
                                  style: EunoraTypography.pageTitleStyle
                                      .copyWith(
                                        color: EunoraOnboardingAccompanimentPage
                                            .title,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                              SizedBox(height: compact ? 8 : 12),
                              SizedBox(
                                width: double.infinity,
                                child: Text(
                                  widget.confirmation != null
                                      ? 'Decide qué datos puede procesar Eunora en tu perfil.'
                                      : _frequencyStep
                                      ? 'Elige con qué frecuencia quieres recibir sugerencias. Podrás cambiarla más adelante.'
                                      : 'Tu intención es la dirección que quieres cuidar. Eunora la usará para adaptar sus intervenciones y mensajes.',
                                  textAlign: TextAlign.center,
                                  style: EunoraTypography.bodyStyle.copyWith(
                                    color: EunoraOnboardingAccompanimentPage
                                        .secondary,
                                  ),
                                ),
                              ),
                              SizedBox(
                                height: compact ? 14 : (confirmation ? 28 : 22),
                              ),
                              if (widget.confirmation != null)
                                widget.confirmation!
                              else if (!_frequencyStep) ...[
                                const _SectionTitle('Elige un área'),
                                SizedBox(height: compact ? 8 : 12),
                                _IntentionPicker(
                                  selected: _intention,
                                  onSelected: _selectIntention,
                                ),
                                SizedBox(height: compact ? 16 : 22),
                                const _SectionTitle(
                                  'Elige la intención que más te represente',
                                ),
                                const SizedBox(height: 8),
                                for (
                                  var index = 0;
                                  index < area.suggestions.length;
                                  index++
                                ) ...[
                                  _StatementCard(
                                    key: ValueKey(
                                      'onboarding-statement-$index',
                                    ),
                                    title: area.suggestions[index],
                                    iconPath:
                                        _statementIcons[_intention]![index],
                                    selected:
                                        _intentionTitle ==
                                        area.suggestions[index],
                                    onPressed: () => _selectStatement(
                                      area.suggestions[index],
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                ],
                              ] else ...[
                                const _SectionTitle(
                                  'Frecuencia de sugerencias',
                                ),
                                SizedBox(height: compact ? 8 : 12),
                                _FrequencyCard(
                                  key: const Key('frequency-frequent'),
                                  value: EunoraSuggestionFrequency.frequent,
                                  selected:
                                      _frequency ==
                                      EunoraSuggestionFrequency.frequent,
                                  title: 'Más frecuente',
                                  subtitle: 'Varias veces al día',
                                  iconPath:
                                      'assets/icons/decorative/sparkles.png',
                                  iconColor: EunoraTokens.purple600,
                                  iconBackground: const Color(0xFFEEE9FF),
                                  onPressed: _selectFrequency,
                                  compact: compact,
                                ),
                                SizedBox(height: compact ? 7 : 9),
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
                                SizedBox(height: compact ? 7 : 9),
                                _FrequencyCard(
                                  key: const Key('frequency-calm'),
                                  value: EunoraSuggestionFrequency.calm,
                                  selected:
                                      _frequency ==
                                      EunoraSuggestionFrequency.calm,
                                  title: 'Más tranquila',
                                  subtitle: 'Solo cuando sea importante',
                                  iconPath: 'assets/icons/decorative/leaf.png',
                                  iconColor: EunoraTokens.purple600,
                                  iconBackground: const Color(0xFFEEE9FF),
                                  onPressed: _selectFrequency,
                                  compact: compact,
                                ),
                                SizedBox(height: compact ? 15 : 22),
                                if (_intentionTitle != null)
                                  _IntentionSummary(title: _intentionTitle!),
                                if (widget.showEmotionLogging) ...[
                                  const SizedBox(height: 12),
                                  _EmotionLoggingCard(
                                    enabled: _emotionLoggingEnabled,
                                    compact: compact,
                                    onPressed: _toggleEmotionLogging,
                                  ),
                                ],
                              ],
                              if (widget.intentionOnly &&
                                  (widget.onPreviewIntention != null ||
                                      widget.onDemoIntention != null)) ...[
                                const SizedBox(height: 4),
                                SizedBox(
                                  width: double.infinity,
                                  child: OutlinedButton.icon(
                                    key: Key(
                                      widget.onDemoIntention != null
                                          ? 'defense-demo-notification'
                                          : 'test-intervention-notification',
                                    ),
                                    onPressed:
                                        widget.previewBusy ||
                                            widget.intentionSaving ||
                                            _preferences.selection == null
                                        ? null
                                        : () =>
                                              (widget.onDemoIntention ??
                                              widget.onPreviewIntention)!(
                                                _preferences.selection!,
                                              ),
                                    icon: const Icon(
                                      Icons.notifications_none_rounded,
                                      size: 19,
                                    ),
                                    label: Text(
                                      widget.previewBusy
                                          ? 'Enviando…'
                                          : widget.onDemoIntention != null
                                          ? 'Demostración local'
                                          : 'Solicitar sugerencia',
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: EunoraTokens.purple600,
                                      minimumSize: const Size.fromHeight(48),
                                      side: const BorderSide(
                                        color: EunoraTokens.purple600,
                                      ),
                                      shape: const StadiumBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  widget.onDemoIntention != null
                                      ? 'Prueba de defensa sin métricas reales ni registro en el servidor.'
                                      : 'Solicita una sugerencia para la intención elegida.',
                                  textAlign: TextAlign.center,
                                  style: EunoraTypography.captionStyle,
                                ),
                              ],
                              if (widget.intentionOnly &&
                                  widget.intentionError != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  widget.intentionError!,
                                  style: EunoraTypography.captionStyle.copyWith(
                                    color: Colors.red.shade700,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPadding,
                          8,
                          horizontalPadding,
                          footerBottom,
                        ),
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
                                : widget.intentionOnly
                                ? widget.intentionSaving ||
                                          widget.previewBusy ||
                                          _intentionTitle == null
                                      ? null
                                      : () => widget.onFinished?.call(
                                          context,
                                          _preferences,
                                        )
                                : !_frequencyStep
                                ? _intentionTitle == null
                                      ? null
                                      : () => _showFrequency(true)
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
                                  : widget.intentionOnly
                                  ? widget.intentionSaving
                                        ? 'Guardando…'
                                        : 'Elegir intención'
                                  : _frequencyStep
                                  ? 'Guardar y continuar'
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
      ),
    );
  }
}

// The icons are presentation-only; the original catalog and its stable keys
// remain the source of the selected statement.
const _statementIcons = <EunoraCareIntention, List<String>>{
  EunoraCareIntention.focus: [
    'assets/icons/navigation/focus.png',
    'assets/icons/features/book.png',
    'assets/icons/features/clock.png',
  ],
  EunoraCareIntention.appTime: [
    'assets/icons/features/social_media.png',
    'assets/icons/features/clock.png',
    'assets/icons/wellbeing/phone_pause.png',
  ],
  EunoraCareIntention.sleep: [
    'assets/icons/decorative/moon.png',
    'assets/icons/wellbeing/phone_pause.png',
    'assets/icons/decorative/leaf.png',
  ],
  EunoraCareIntention.emotions: [
    'assets/icons/emotions/emotion.png',
    'assets/icons/decorative/heart.png',
    'assets/icons/decorative/lotus.png',
  ],
  EunoraCareIntention.goals: [
    'assets/icons/features/plan.png',
    'assets/icons/features/goal.png',
    'assets/icons/features/task.png',
  ],
};

class _StatementCard extends StatelessWidget {
  const _StatementCard({
    super.key,
    required this.title,
    required this.iconPath,
    required this.selected,
    required this.onPressed,
  });

  final String title;
  final String iconPath;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: selected ? const Color(0xFFF7F5FF) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? const Color(0xFFC8BFFF) : const Color(0xFFE4E9F0),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xFFEEE9FF)
                        : const Color(0xFFF3F5F5),
                    shape: BoxShape.circle,
                  ),
                  child: Image.asset(
                    iconPath,
                    width: 22,
                    height: 22,
                    fit: BoxFit.contain,
                    color: EunoraOnboardingAccompanimentPage.title,
                    colorBlendMode: BlendMode.srcIn,
                    filterQuality: FilterQuality.high,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: EunoraTypography.bodyStyle.copyWith(
                      color: EunoraOnboardingAccompanimentPage.title,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                _SelectionRadio(selected: selected),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _IntentionSummary extends StatelessWidget {
  const _IntentionSummary({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('onboarding-intention-summary'),
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFF1EDFC),
      border: Border.all(color: const Color(0xFFE9E3F8)),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tu intención',
          style: EunoraTypography.cardTitleStyle.copyWith(
            color: EunoraOnboardingAccompanimentPage.purple,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          title,
          style: EunoraTypography.sectionTitleStyle.copyWith(
            color: EunoraOnboardingAccompanimentPage.title,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Esta elección guía tus intervenciones y mensajes.',
          style: EunoraTypography.captionStyle.copyWith(
            color: EunoraOnboardingAccompanimentPage.secondary,
          ),
        ),
      ],
    ),
  );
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
        constraints: BoxConstraints(minHeight: compact ? 58 : 62),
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
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                      width: 22,
                      height: 22,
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
                          style: EunoraTypography.cardTitleStyle.copyWith(
                            color: EunoraOnboardingAccompanimentPage.title,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final regular =
            constraints.maxWidth >= 270 &&
            MediaQuery.textScalerOf(context).scale(12) <= 14;
        final firstRowWidth = constraints.maxWidth - 14;
        double? width(double fraction, {bool firstRow = true}) => regular
            ? (firstRow ? firstRowWidth : constraints.maxWidth) * fraction
            : null;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 7,
              runSpacing: 7,
              children: [
                _IntentionChip(
                  key: const Key('intention-focus'),
                  value: EunoraCareIntention.focus,
                  label: 'Enfoque',
                  width: width(.29),
                  background: const Color(0xFFBFEDDD),
                  foreground: const Color(0xFF176B66),
                  selected: selected == EunoraCareIntention.focus,
                  onPressed: onSelected,
                ),
                _IntentionChip(
                  key: const Key('intention-appTime'),
                  value: EunoraCareIntention.appTime,
                  label: 'Tiempo en apps',
                  width: width(.43),
                  background: const Color(0xFFDDEBFC),
                  foreground: const Color(0xFF587BB4),
                  selected: selected == EunoraCareIntention.appTime,
                  onPressed: onSelected,
                ),
                _IntentionChip(
                  key: const Key('intention-sleep'),
                  value: EunoraCareIntention.sleep,
                  label: 'Sueño',
                  width: width(.27),
                  background: const Color(0xFFE8E1FF),
                  foreground: const Color(0xFF7563B9),
                  selected: selected == EunoraCareIntention.sleep,
                  onPressed: onSelected,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 7,
              children: [
                _IntentionChip(
                  key: const Key('intention-emotions'),
                  value: EunoraCareIntention.emotions,
                  label: 'Emociones',
                  width: width(.36, firstRow: false),
                  background: const Color(0xFFF8DCE4),
                  foreground: const Color(0xFFA65F73),
                  selected: selected == EunoraCareIntention.emotions,
                  onPressed: onSelected,
                ),
                _IntentionChip(
                  key: const Key('intention-goals'),
                  value: EunoraCareIntention.goals,
                  label: 'Objetivos',
                  width: width(.33, firstRow: false),
                  background: const Color(0xFFFFEFCF),
                  foreground: const Color(0xFFA97731),
                  selected: selected == EunoraCareIntention.goals,
                  onPressed: onSelected,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _IntentionChip extends StatelessWidget {
  const _IntentionChip({
    super.key,
    required this.value,
    required this.label,
    this.width,
    required this.background,
    required this.foreground,
    required this.selected,
    required this.onPressed,
  });

  final EunoraCareIntention value;
  final String label;
  final double? width;
  final Color background;
  final Color foreground;
  final bool selected;
  final ValueChanged<EunoraCareIntention> onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: 'Área ${findIntentionArea(value.categoryId)!.label}',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: width,
        constraints: const BoxConstraints(minHeight: 34),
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
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Text(
                label,
                textAlign: TextAlign.center,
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
