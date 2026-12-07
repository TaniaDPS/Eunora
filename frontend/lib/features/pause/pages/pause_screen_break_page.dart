import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../widgets/pause_recording.dart';

class EunoraPauseScreenBreakPage extends StatefulWidget {
  const EunoraPauseScreenBreakPage({super.key});

  @override
  State<EunoraPauseScreenBreakPage> createState() =>
      _EunoraPauseScreenBreakPageState();
}

class _EunoraPauseScreenBreakPageState
    extends State<EunoraPauseScreenBreakPage> {
  // Configuración fija y estado.
  static const _backgroundAsset =
      'assets/images/backgrounds/05_botanical_background_desconnect.png';
  static const _iconAsset = 'assets/images/ilustration/no_screen.png';
  static const _totalSeconds = 120;
  static const _items = [
    'Deja el teléfono boca abajo',
    'Respira y mira a tu alrededor',
    'Vuelve cuando te sientas listo',
  ];

  Timer? _timer;
  int _remaining = _totalSeconds;
  bool _started = false;
  bool _paused = false;

  // Datos derivados del estado.
  String get _timeText {
    final minutes = _remaining ~/ 60;
    final seconds = _remaining % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  // Ciclo de vida.
  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // Acciones y temporizador.
  Future<void> _start() async {
    if (!await PauseRecording.start(context) || !mounted) return;
    setState(() {
      _started = true;
      _paused = false;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _paused || PauseRecording.of(context)?.helpOpen == true) {
        return;
      }
      if (_remaining <= 1) {
        _timer?.cancel();
        setState(() => _remaining = 0);
        PauseRecording.finish(context);
      } else {
        setState(() => _remaining--);
      }
    });
  }

  void _finish() {
    if (_remaining > 0) return;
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
            errorBuilder: (_, _, _) =>
                const ColoredBox(color: EunoraTokens.coral50),
          ),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
              child: Column(
                children: [
                  _header(context),
                  const SizedBox(height: 20),
                  _pill('Descanso de 5 minutos'),
                  const SizedBox(height: 14),
                  _iconPlaceholder(),
                  const SizedBox(height: 22),
                  Text(
                    _timeText,
                    style: EunoraTypography.pageTitleStyle.copyWith(
                      color: EunoraTokens.coral700,
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Aleja la mirada de la\npantalla',
                    textAlign: TextAlign.center,
                    style: EunoraTypography.pageTitleStyle.copyWith(
                      color: EunoraTokens.coral700,
                    ),
                  ),
                  const SizedBox(height: 22),
                  _numberedList(),
                  const SizedBox(height: 30),
                  _actionButton(),
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: _started
                        ? () => PauseRecording.finish(context, completed: false)
                        : null,
                    child: Text(
                      'Terminar antes',
                      style: EunoraTypography.bodyStyle.copyWith(
                        color: EunoraTokens.teal700,
                      ),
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

  // Secciones visuales en el orden en que aparecen.
  Widget _header(BuildContext context) => Row(
    children: [
      IconButton(
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(Icons.arrow_back),
        color: EunoraTokens.ink,
      ),
      const SizedBox(width: 2),
      Flexible(
        child: Text(
          'Pausa sin pantalla',
          style: EunoraTypography.sectionTitleStyle.copyWith(
            color: EunoraTokens.ink,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      const PauseHelpButton(),
    ],
  );

  Widget _pill(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
    decoration: BoxDecoration(
      color: EunoraTokens.coral100,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: EunoraTypography.captionStyle.copyWith(
        color: EunoraTokens.coral700,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  Widget _iconPlaceholder() => Container(
    width: 240,
    height: 240,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: EunoraTokens.coral100.withValues(alpha: .9),
    ),
    child: Padding(
      padding: const EdgeInsets.all(2),
      child: Image.asset(
        _iconAsset,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const Icon(
          Icons.self_improvement,
          size: 70,
          color: EunoraTokens.coral600,
        ),
      ),
    ),
  );

  Widget _numberedList() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: EunoraTokens.coral300, width: 1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: List.generate(_items.length, (index) {
          return _numberedRow(
            index + 1,
            _items[index],
            index < _items.length - 1,
          );
        }),
      ),
    );
  }

  Widget _numberedRow(int number, String text, bool showDivider) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 42),
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white,
        border: showDivider
            ? const Border(
                bottom: BorderSide(color: EunoraTokens.coral300, width: 1),
              )
            : null,
      ),
      child: Row(
        children: [
          Container(
            width: 25,
            height: 25,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: EunoraTokens.coral100,
            ),
            child: Text(
              '$number',
              style: EunoraTypography.cardTitleStyle.copyWith(
                color: EunoraTokens.coral700,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: EunoraTypography.cardTitleStyle.copyWith(
                color: EunoraTokens.coral700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionButton() {
    final enabled = _started && _remaining == 0;
    return SizedBox(
      width: double.infinity,
      height: 46,
      child: FilledButton(
        onPressed: !_started ? _start : (enabled ? _finish : null),
        style: FilledButton.styleFrom(
          backgroundColor: EunoraTokens.coral600,
          foregroundColor: Colors.white,
          disabledBackgroundColor: EunoraTokens.coral600.withValues(alpha: .35),
        ),
        child: Text(
          !_started
              ? 'Iniciar'
              : (enabled
                    ? 'Continuar'
                    : (_paused ? 'En pausa' : 'Descansando...')),
        ),
      ),
    );
  }
}
