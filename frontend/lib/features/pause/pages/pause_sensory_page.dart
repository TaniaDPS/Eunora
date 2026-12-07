import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../widgets/pause_recording.dart';

class EunoraPauseSensoryPage extends StatefulWidget {
  const EunoraPauseSensoryPage({super.key});

  @override
  State<EunoraPauseSensoryPage> createState() => _EunoraPauseSensoryPageState();
}

class _EunoraPauseSensoryPageState extends State<EunoraPauseSensoryPage> {
  // Contenido fijo de la actividad.
  static const _steps = [
    (
      number: '5',
      title: 'Encuentra 5 cosas que\npuedas ver',
      icon: Icons.visibility_outlined,
      options: ['Un color', 'Una forma', 'Un objeto', 'Una textura', 'Una luz'],
    ),
    (
      number: '4',
      title: 'Nota 4 cosas que\npuedas tocar',
      icon: Icons.touch_app_outlined,
      options: ['Tu ropa', 'Tus manos', 'El suelo', 'Una superficie'],
    ),
    (
      number: '3',
      title: 'Escucha 3 sonidos\na tu alrededor',
      icon: Icons.hearing_outlined,
      options: ['Una voz', 'Un sonido cercano', 'Un sonido lejano'],
    ),
    (
      number: '2',
      title: 'Reconoce 2 aromas',
      icon: Icons.air_outlined,
      options: ['Un aroma', 'El aire'],
    ),
    (
      number: '1',
      title: 'Nota 1 sabor o sensación en tu boca',
      icon: Icons.sentiment_satisfied_alt_outlined,
      options: ['Un sabor'],
    ),
  ];

  // Estado de la actividad.
  int _step = 0;
  bool _started = false;
  final Set<int> _selected = {};

  // Datos derivados del estado.
  bool get _canContinue => _selected.length >= int.parse(_steps[_step].number);

  // Acciones y navegación.
  Future<void> _start() async {
    if (!await PauseRecording.start(context) || !mounted) return;
    setState(() => _started = true);
  }

  void _continue() {
    if (!_canContinue) return;
    if (_step == _steps.length - 1) {
      _finish();
      return;
    }
    setState(() {
      _step += 1;
      _selected.clear();
    });
  }

  void _finish() {
    if (!mounted) return;
    PauseRecording.finish(context);
  }

  // Composición visual principal.
  @override
  Widget build(BuildContext context) {
    final current = _steps[_step];
    final target = int.parse(current.number);

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/images/backgrounds/05_botanical_background_clear.png',
              fit: BoxFit.cover,
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                _header(),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
                    child: Column(
                      children: [
                        _badge(),
                        const SizedBox(height: 14),
                        Text(
                          'Vuelve al presente',
                          style: EunoraTypography.pageTitleStyle.copyWith(
                            color: EunoraTokens.teal700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Observa tu entorno sin apurarte.',
                          style: EunoraTypography.captionStyle.copyWith(
                            color: EunoraTokens.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 20),
                        _progress(),
                        const SizedBox(height: 12),
                        _squareBanner(current),
                        const SizedBox(height: 12),
                        Text(
                          'Toca uno por cada cosa que encuentres',
                          style: EunoraTypography.captionStyle.copyWith(
                            color: EunoraTokens.teal700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _selectionSquares(target),
                        const SizedBox(height: 20),
                        _continueButton(),
                        if (_started) ...[
                          const SizedBox(height: 4),
                          TextButton(
                            onPressed: () => PauseRecording.finish(
                              context,
                              completed: false,
                            ),
                            child: const Text('Terminar antes'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Secciones visuales en el orden en que aparecen.
  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(10, 4, 18, 0),
    child: Row(
      children: [
        IconButton(
          onPressed: () => Navigator.maybePop(context),
          icon: const Icon(Icons.arrow_back),
        ),
        Expanded(
          child: Text(
            'Pausa sensorial',
            style: EunoraTypography.sectionTitleStyle.copyWith(
              color: Color(0xFF102A31),
            ),
          ),
        ),
        const PauseHelpButton(),
      ],
    ),
  );

  Widget _badge() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
    decoration: BoxDecoration(
      color: EunoraTokens.teal100,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(
      'Pausa 5-4-3-2-1',
      style: EunoraTypography.captionStyle.copyWith(
        color: EunoraTokens.teal700,
      ),
    ),
  );

  Widget _progress() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Paso ${_step + 1} de 5',
        style: EunoraTypography.captionStyle.copyWith(
          color: EunoraTokens.muted,
        ),
      ),
      const SizedBox(height: 7),
      Row(
        children: List.generate(
          5,
          (index) => Expanded(
            child: Container(
              height: 8,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: index <= _step
                    ? EunoraTokens.teal400
                    : EunoraTokens.neutral200,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _squareBanner(
    ({String number, String title, IconData icon, List<String> options})
    current,
  ) {
    const images = [
      'assets/images/ilustration/sensory_sight.png',
      'assets/images/ilustration/sensory_touch.png',
      'assets/images/ilustration/sensory_hearing.png',
      'assets/images/ilustration/sensory_smell.png',
      'assets/images/ilustration/sensory_taste.png',
    ];

    const hints = [
      'Un color, una forma, una luz…',
      'Tu ropa, una superficie, tus manos…',
      'Una voz, el viento, un sonido lejano…',
      'Una flor, una bebida, el aire…',
      'Un sabor que permanezca o un sorbo de agua…',
    ];

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: const Color(0xFFE6F5F0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 3 / 2,
              child: Image.asset(
                images[_step],
                fit: BoxFit.contain,
                excludeFromSemantics: true,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              child: Column(
                children: [
                  Text(
                    current.title.replaceAll('\n', ' '),
                    textAlign: TextAlign.center,
                    style: EunoraTypography.sectionTitleStyle.copyWith(
                      color: EunoraTokens.teal700,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    hints[_step],
                    textAlign: TextAlign.center,
                    style: EunoraTypography.captionStyle.copyWith(
                      color: EunoraTokens.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _selectionSquares(int target) => Wrap(
    spacing: 8,
    runSpacing: 8,
    alignment: WrapAlignment.center,
    children: List.generate(
      target,
      (index) => InkWell(
        onTap: !_started
            ? _start
            : () => setState(() {
                if (_selected.contains(index)) {
                  _selected.remove(index);
                } else {
                  _selected.add(index);
                }
              }),
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: _selected.contains(index)
                ? EunoraTokens.teal300
                : Colors.white.withValues(alpha: .82),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _selected.contains(index)
                  ? EunoraTokens.teal600
                  : EunoraTokens.neutral400,
              width: _selected.contains(index) ? 2 : 1,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _continueButton() => SizedBox(
    width: double.infinity,
    height: 50,
    child: FilledButton(
      onPressed: !_started
          ? _start
          : _canContinue
          ? _continue
          : null,
      style: FilledButton.styleFrom(
        backgroundColor: EunoraTokens.teal600,
        disabledBackgroundColor: EunoraTokens.teal600.withValues(alpha: .30),
        shape: const StadiumBorder(),
      ),
      child: Text(
        !_started ? 'Iniciar' : 'Continuar',
        style: EunoraTypography.bodyStyle,
      ),
    ),
  );
}
