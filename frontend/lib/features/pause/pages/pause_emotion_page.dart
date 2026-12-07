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
  final _scrollController = ScrollController();
  int _step = 0;
  bool _finishing = false;

  static const _titles = [
    'Observa tu cuerpo',
    'Dale espacio',
    'Explora lo que notas',
    '¿Qué necesitas ahora?',
  ];

  static const _subtitles = [
    'Recorre tu cuerpo con atención, sin intentar cambiar nada.',
    'Explora lo que sientes sin buscar una respuesta perfecta.',
    'Una misma sensación puede acompañar emociones distintas.',
    'Elige mentalmente un paso pequeño.',
  ];

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _changeStep(int value) {
    setState(() => _step = value);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  Future<void> _finish({required bool completed}) async {
    if (_finishing) return;
    setState(() => _finishing = true);
    try {
      await PauseRecording.finish(context, completed: completed);
    } finally {
      if (mounted) setState(() => _finishing = false);
    }
  }

  void _back() {
    if (_finishing) return;
    if (_step > 0) {
      _changeStep(_step - 1);
    } else {
      _finish(completed: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lastStep = _step == _titles.length - 1;
    return Scaffold(
      backgroundColor: EunoraTokens.pink50,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/images/backgrounds/05_botanical_background_feel.png',
            fit: BoxFit.cover,
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: _finishing ? null : _back,
                        tooltip: 'Volver',
                        icon: const Icon(Icons.arrow_back),
                        color: EunoraTokens.ink,
                      ),
                      Expanded(
                        child: Text(
                          'Identificar mi emoción',
                          style: EunoraTypography.sectionTitleStyle.copyWith(
                            color: EunoraTokens.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const PauseHelpButton(),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Paso ${_step + 1} de ${_titles.length}',
                    style: EunoraTypography.captionStyle.copyWith(
                      color: EunoraTokens.pink700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      for (var index = 0; index < _titles.length; index++)
                        Expanded(
                          child: Container(
                            height: 5,
                            margin: EdgeInsets.only(
                              right: index < _titles.length - 1 ? 5 : 0,
                            ),
                            decoration: BoxDecoration(
                              color: index <= _step
                                  ? EunoraTokens.pink500
                                  : EunoraTokens.pink100,
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final imageHeight = (constraints.maxHeight * .28).clamp(
                          90.0,
                          150.0,
                        );
                        return SingleChildScrollView(
                          controller: _scrollController,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: constraints.maxHeight,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  _titles[_step],
                                  textAlign: TextAlign.center,
                                  style: EunoraTypography.pageTitleStyle
                                      .copyWith(
                                        color: EunoraTokens.pink700,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                                const SizedBox(height: 6),
                                _text(_subtitles[_step], centered: true),
                                const SizedBox(height: 14),
                                ..._content(imageHeight),
                                const SizedBox(height: 8),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: _finishing
                        ? null
                        : () {
                            if (lastStep) {
                              _finish(completed: true);
                            } else {
                              _changeStep(_step + 1);
                            }
                          },
                    style: FilledButton.styleFrom(
                      backgroundColor: EunoraTokens.pink500,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                    ),
                    child: Text(
                      lastStep ? 'Finalizar' : 'Continuar',
                      style: EunoraTypography.bodyStyle.copyWith(
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _finishing
                        ? null
                        : () => _finish(completed: false),
                    child: const Text(
                      'Terminar antes',
                      style: TextStyle(color: EunoraTokens.pink700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _content(double imageHeight) {
    if (_step == 0) {
      return [
        _card(
          Column(
            children: [
              Image.asset(
                'assets/images/ilustration/emotion_man_flat.png',
                height: imageHeight,
                fit: BoxFit.contain,
                semanticLabel: 'Hombre con postura relajada',
              ),
              const SizedBox(height: 14),
              _guide(
                Icons.face_outlined,
                'Rostro, mandíbula y cuello',
                '¿Aprietas los dientes? ¿Notas calor, tensión o relajación?',
              ),
              _guide(
                Icons.favorite_border,
                'Pecho y abdomen',
                '¿Cómo notas tu respiración? ¿Hay un nudo, mariposas o alguna otra sensación?',
              ),
              _guide(
                Icons.accessibility_new,
                'Hombros, brazos y piernas',
                '¿Notas rigidez, pesadez, inquietud o ganas de moverte?',
                last: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          _text(
            'También puedes notar comodidad o nada en particular. Está bien.',
          ),
          tinted: true,
        ),
      ];
    }

    if (_step == 1) {
      return [
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Image.asset(
            'assets/images/ilustration/emotion_reflection.png',
            width: double.infinity,
            height: 130,
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          ),
        ),
        const SizedBox(height: 12),
        _card(
          Column(
            children: [
              _guide(
                Icons.search,
                '1 · Nota la sensación',
                '¿Cómo la describirías? ¿Es suave, intensa, constante o cambia?',
              ),
              _guide(
                Icons.chat_bubble_outline,
                '2 · Mira el contexto',
                '¿Qué estaba pasando antes? ¿Qué pensamientos o recuerdos aparecen?',
              ),
              _guide(
                Icons.favorite_border,
                '3 · Busca una palabra',
                '¿Preocupación, miedo, enojo, tristeza, alegría, entusiasmo o calma? '
                    'Puedes sentir varias cosas a la vez.',
                last: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _text(
          'No necesitas saberlo todavía. En el siguiente paso encontrarás ejemplos para orientarte.',
          centered: true,
        ),
      ];
    }

    if (_step == 2) {
      return [
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _example(
                'Si notas tensión',
                '¿Hay preocupación, frustración o mucho esfuerzo?',
              ),
              _example(
                'Si notas inquietud o mariposas',
                '¿Sientes nervios, incertidumbre, ilusión o entusiasmo?',
              ),
              _example(
                'Si notas pesadez o poca energía',
                '¿Hay tristeza, desánimo o simplemente cansancio?',
              ),
              _example(
                'Si notas calor',
                '¿Hay vergüenza, enojo o entusiasmo? Considera también el ambiente o el movimiento.',
              ),
              _example(
                'Si notas ligereza o relajación',
                '¿Sientes calma, alegría, alivio o comodidad?',
              ),
              _text(
                'Si no lo reconoces, date tiempo. No necesitas ponerle un nombre.',
              ),
            ],
          ),
          tinted: true,
        ),
        const SizedBox(height: 10),
        _text(
          'Las sensaciones también pueden tener causas físicas. '
          'Estos ejemplos no son un diagnóstico.',
          centered: true,
        ),
      ];
    }

    return [
      _card(
        Column(
          children: [
            _guide(
              Icons.spa_outlined,
              'Un momento de tranquilidad',
              'Baja el ritmo y date espacio sin exigirte resolverlo todo.',
            ),
            _guide(
              Icons.directions_walk,
              'Moverte o descansar',
              'Cambia de postura, estírate con suavidad o permite que tu cuerpo descanse.',
            ),
            _guide(
              Icons.forum_outlined,
              'Hablar con alguien',
              'Busca compañía o comparte lo que sientes si te ayudaría.',
            ),
            _guide(
              Icons.favorite_border,
              'Tratarte con amabilidad',
              'Reconoce lo que estás viviendo sin juzgarte por sentirlo.',
            ),
            _guide(
              Icons.visibility_outlined,
              'Seguir observando',
              'Puedes darte tiempo si todavía no sabes qué necesitas.',
              last: true,
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _card(
        _text(
          'No tienes que cambiar lo que sientes para terminar esta pausa.',
          centered: true,
        ),
        tinted: true,
      ),
    ];
  }

  Widget _text(String value, {bool centered = false}) {
    return Text(
      value,
      textAlign: centered ? TextAlign.center : TextAlign.start,
      style: EunoraTypography.secondaryStyle.copyWith(
        color: EunoraTokens.textSecondary,
        height: 1.35,
      ),
    );
  }

  Widget _card(Widget child, {bool tinted = false}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tinted
            ? EunoraTokens.pink100.withValues(alpha: .92)
            : Colors.white.withValues(alpha: .94),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: EunoraTokens.pink200),
      ),
      child: child,
    );
  }

  Widget _guide(
    IconData icon,
    String title,
    String description, {
    bool last = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: EunoraTokens.pink100,
            child: Icon(icon, color: EunoraTokens.pink700, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: EunoraTypography.bodyStyle.copyWith(
                    color: EunoraTokens.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                _text(description),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _example(String title, String description) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: EunoraTypography.bodyStyle.copyWith(
              color: EunoraTokens.pink700,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          _text(description),
        ],
      ),
    );
  }
}
