import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../widgets/pause_recording.dart';

class EunoraPauseEmotionPage extends StatefulWidget {
  const EunoraPauseEmotionPage({super.key});

  @override
  State<EunoraPauseEmotionPage> createState() => _EunoraPauseEmotionPageState();
}

class _EunoraPauseEmotionPageState extends State<EunoraPauseEmotionPage> {
  // Contenido fijo de la actividad.
  static const _backgroundAsset =
      'assets/images/backgrounds/05_botanical_background_feel.png';

  static const _bodyIcon = 'assets/images/ilustration/body.png';

  static const _zones = [
    'Cabeza o mandíbula',
    'Garganta',
    'Pecho',
    'Estómago',
    'Hombros o cuello',
    'Manos o brazos',
    'Piernas',
    'Todo el cuerpo',
  ];

  static const _sensations = [
    'Vacío',
    'Apretado',
    'Nudo',
    'Calor',
    'Presión',
    'Tensión',
    'Hormigueo',
    'Pesadez',
  ];

  // Estado de la actividad.
  int _step = 0;

  final _selectedZones = <String>{};
  final _selectedSensations = <String>{};

  // Datos derivados del estado.
  bool get _canContinue {
    if (_step == 0) {
      return _selectedZones.isNotEmpty;
    }

    if (_step == 1) {
      return _selectedSensations.isNotEmpty;
    }

    return true;
  }

  // Acciones y navegación.
  void _continue() {
    if (!_canContinue) {
      return;
    }

    if (_step < 2) {
      setState(() {
        _step++;
      });
      return;
    }

    PauseRecording.finish(context);
  }

  // Composición visual principal.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: EunoraTokens.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            _backgroundAsset,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) {
              return const ColoredBox(color: EunoraTokens.pink50);
            },
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight - 24,
                    ),
                    child: Column(
                      children: [
                        _header(context),
                        const SizedBox(height: 12),
                        _stepContent(),
                        const SizedBox(height: 16),
                        _continueButton(),
                        const SizedBox(height: 2),
                        TextButton(
                          onPressed: () {
                            Navigator.of(context).maybePop();
                          },
                          child: Text(
                            'Terminar antes',
                            style: EunoraTypography.captionStyle.copyWith(
                              color: EunoraTokens.teal700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // Secciones visuales en el orden en que aparecen.
  Widget _stepContent() {
    if (_step == 0) {
      return Column(
        children: [
          _pill('Paso 1 de 3 · Observar'),

          const SizedBox(height: 10),

          _bodyIllustration(),

          const SizedBox(height: 8),

          Text(
            '¿Dónde lo notas?',
            textAlign: TextAlign.center,
            style: EunoraTypography.pageTitleStyle.copyWith(
              color: EunoraTokens.pink700,
            ),
          ),

          const SizedBox(height: 4),

          Text(
            'Puedes elegir una o varias zonas.',
            textAlign: TextAlign.center,
            style: EunoraTypography.captionStyle.copyWith(
              color: EunoraTokens.textSecondary,
            ),
          ),

          const SizedBox(height: 10),

          _zonesGrid(),

          const SizedBox(height: 4),

          Text(
            'No logro ubicarlo todavía',
            style: EunoraTypography.captionStyle.copyWith(
              color: EunoraTokens.textSecondary,
            ),
          ),
        ],
      );
    }

    if (_step == 1) {
      return Padding(
        padding: const EdgeInsets.only(top: 30),
        child: Column(
          children: [
            _pill('Paso 2 de 3 · Qué noto'),

            const SizedBox(height: 10),

            _bodyIllustration(),

            const SizedBox(height: 8),

            Text(
              '¿Cómo se siente?',
              textAlign: TextAlign.center,
              style: EunoraTypography.pageTitleStyle.copyWith(
                color: EunoraTokens.pink700,
              ),
            ),

            const SizedBox(height: 4),

            Text(
              'Elige una o varias sensaciones que reconozcas.',
              textAlign: TextAlign.center,
              style: EunoraTypography.captionStyle.copyWith(
                color: EunoraTokens.textSecondary,
              ),
            ),

            const SizedBox(height: 12),

            _sensationsGrid(),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        children: [
          _pill('Paso 3 de 3 · Recomendación'),

          const SizedBox(height: 18),

          SizedBox(
            width: double.infinity,
            height: 170,
            child: Center(
              child: Image.asset(
                _bodyIcon,
                width: 170,
                height: 170,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.self_improvement_outlined,
                  size: 120,
                  color: EunoraTokens.pink600,
                ),
              ),
            ),
          ),

          const SizedBox(height: 12),

          Text(
            'Una recomendación para ti',
            textAlign: TextAlign.center,
            style: EunoraTypography.pageTitleStyle.copyWith(
              color: EunoraTokens.pink700,
            ),
          ),

          const SizedBox(height: 8),

          Text(
            'Ahora que reconociste lo que ocurre en tu cuerpo, puedes hacer una pausa y observarlo con calma.',
            textAlign: TextAlign.center,
            style: EunoraTypography.captionStyle.copyWith(
              color: EunoraTokens.textSecondary,
            ),
          ),

          const SizedBox(height: 18),

          Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 105),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              color: EunoraTokens.pink100.withValues(alpha: 0.90),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              'Prueba inhalar lentamente por la nariz y exhalar por la boca. No necesitas cambiar lo que sientes; solo darte un momento para notarlo.',
              textAlign: TextAlign.center,
              style: EunoraTypography.captionStyle.copyWith(
                color: EunoraTokens.pink700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Row(
      children: [
        IconButton(
          onPressed: () {
            Navigator.of(context).maybePop();
          },
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          icon: const Icon(Icons.arrow_back, size: 24),
          color: EunoraTokens.ink,
        ),
        const SizedBox(width: 6),
        Text(
          'Identificar mi emoción',
          style: EunoraTypography.sectionTitleStyle.copyWith(
            color: EunoraTokens.ink,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _pill(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      decoration: BoxDecoration(
        color: EunoraTokens.pink100,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: EunoraTypography.captionStyle.copyWith(
          color: EunoraTokens.pink700,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _bodyIllustration() {
    return SizedBox(
      width: double.infinity,
      height: 205,
      child: Center(
        child: Image.asset(
          _bodyIcon,
          width: 220,
          height: 220,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) {
            return const Icon(
              Icons.accessibility_new,
              size: 130,
              color: EunoraTokens.pink600,
            );
          },
        ),
      ),
    );
  }

  Widget _zonesGrid() {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _zones.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 9,
        mainAxisSpacing: 9,
        mainAxisExtent: 48,
      ),
      itemBuilder: (_, index) {
        final zone = _zones[index];
        final selected = _selectedZones.contains(zone);

        return _selectableBox(
          text: zone,
          selected: selected,
          onTap: () {
            setState(() {
              if (selected) {
                _selectedZones.remove(zone);
              } else {
                _selectedZones.add(zone);
              }
            });
          },
        );
      },
    );
  }

  Widget _sensationsGrid() {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _sensations.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 7,
        mainAxisSpacing: 6,
        mainAxisExtent: 38,
      ),
      itemBuilder: (_, index) {
        final sensation = _sensations[index];
        final selected = _selectedSensations.contains(sensation);

        return _selectableBox(
          text: sensation,
          selected: selected,
          onTap: () {
            setState(() {
              if (selected) {
                _selectedSensations.remove(sensation);
              } else {
                _selectedSensations.add(sensation);
              }
            });
          },
        );
      },
    );
  }

  Widget _selectableBox({
    required String text,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? EunoraTokens.pink100
              : Colors.white.withValues(alpha: .90),
          border: Border.all(color: EunoraTokens.pink300, width: 1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                overflow: TextOverflow.ellipsis,
                style: EunoraTypography.captionStyle.copyWith(
                  color: EunoraTokens.pink700,
                ),
              ),
            ),
            Container(
              width: 21,
              height: 21,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? EunoraTokens.pink500 : Colors.transparent,
                border: Border.all(color: EunoraTokens.pink300, width: 1.2),
              ),
              child: selected
                  ? const Icon(Icons.circle, size: 8, color: Colors.white)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _continueButton() {
    return SizedBox(
      width: double.infinity,
      height: 46,
      child: FilledButton(
        onPressed: _canContinue ? _continue : null,
        style: FilledButton.styleFrom(
          backgroundColor: EunoraTokens.pink500,
          foregroundColor: Colors.white,
          disabledBackgroundColor: EunoraTokens.pink300.withValues(alpha: .55),
        ),
        child: Text(
          'Continuar',
          style: EunoraTypography.secondaryStyle.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
