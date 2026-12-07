import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../widgets/pause_recording.dart';

import 'package:shared_preferences/shared_preferences.dart';

/// Pantalla independiente para la pausa "Descarga mental".
///
/// No necesita un ícono: el área de escritura es el elemento principal de
/// esta pausa, tal como está planteado en Figma.
class EunoraPauseMentalDumpPage extends StatefulWidget {
  const EunoraPauseMentalDumpPage({super.key});

  @override
  State<EunoraPauseMentalDumpPage> createState() =>
      _EunoraPauseMentalDumpPageState();
}

class _EunoraPauseMentalDumpPageState extends State<EunoraPauseMentalDumpPage> {
  // Estado, recursos y controladores.
  static const _backgroundAsset =
      'assets/images/backgrounds/05_botanical_background_clear.png';

  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  late final Future<String> _draftKey;

  // Ciclo de vida.
  @override
  void initState() {
    super.initState();
    _draftKey = PauseRecording.privateDraftKey(context);
    _restoreDraft();
  }

  Future<void> _restoreDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final key = await _draftKey;
    if (mounted && _controller.text.isEmpty) {
      _controller.text = prefs.getString(key) ?? '';
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  // Acciones del usuario.
  Future<void> _finishAndDelete() async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.remove(await _draftKey) || !mounted) {
      return;
    }
    _controller.clear();
    FocusManager.instance.primaryFocus?.unfocus();
    PauseRecording.finish(context);
  }

  Future<void> _saveForLater() async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(await _draftKey, _controller.text)) {
      return;
    }
    if (!mounted) return;
    await PauseRecording.finish(context);
  }

  // Composición visual principal.
  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: EunoraTokens.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            _backgroundAsset,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) =>
                const ColoredBox(color: Color(0xFFF5FBFA)),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(14, 10, 14, 18 + bottomInset),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight - 28,
                    ),
                    child: Column(
                      children: [
                        _header(context),
                        const SizedBox(height: 24),
                        _suggestedTime(),
                        const SizedBox(height: 16),
                        Text(
                          'Suelta lo que tienes en\nmente',
                          textAlign: TextAlign.center,
                          style: EunoraTypography.pageTitleStyle.copyWith(
                            color: EunoraTokens.teal700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Escribe sin ordenar. Solo tú verás esto.',
                          textAlign: TextAlign.center,
                          style: EunoraTypography.captionStyle.copyWith(
                            color: EunoraTokens.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 20),
                        _linedWritingArea(),
                        const SizedBox(height: 22),
                        _privacyHint(),
                        const SizedBox(height: 28),
                        _primaryButton(),
                        const SizedBox(height: 10),
                        _secondaryButton(),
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
  Widget _header(BuildContext context) {
    return Row(
      children: [
        IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 36, height: 36),
          icon: const Icon(Icons.arrow_back, size: 24),
          color: EunoraTokens.ink,
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            'Descarga mental',
            style: EunoraTypography.sectionTitleStyle.copyWith(
              color: EunoraTokens.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const PauseHelpButton(),
      ],
    );
  }

  Widget _suggestedTime() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      decoration: BoxDecoration(
        color: EunoraTokens.teal200.withValues(alpha: .82),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        '3 minutos sugeridos',
        style: EunoraTypography.captionStyle.copyWith(
          color: EunoraTokens.teal700,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _linedWritingArea() {
    return Container(
      height: 300,
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .84),
        border: Border.all(color: EunoraTokens.teal500, width: 1.2),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Stack(
        children: [
          TextField(
            controller: _controller,
            focusNode: _focusNode,
            expands: true,
            maxLines: null,
            minLines: null,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            style: EunoraTypography.secondaryStyle.copyWith(
              color: EunoraTokens.ink,
            ),
            decoration: InputDecoration(
              hintText: 'Tengo dando vueltas...',
              hintStyle: EunoraTypography.captionStyle.copyWith(
                color: EunoraTokens.muted,
              ),
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
              isCollapsed: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _privacyHint() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: EunoraTokens.teal100.withValues(alpha: .88),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_outline, size: 18, color: EunoraTokens.teal500),
          const SizedBox(width: 7),
          Text(
            'Puedes borrarlo al terminar',
            style: EunoraTypography.captionStyle.copyWith(
              color: EunoraTokens.teal700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _primaryButton() {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton(
        onPressed: _finishAndDelete,
        style: FilledButton.styleFrom(
          backgroundColor: EunoraTokens.teal600,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(25),
          ),
        ),
        child: Text(
          'Terminar y borrar',
          style: EunoraTypography.secondaryStyle.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _secondaryButton() {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: OutlinedButton(
        onPressed: _saveForLater,
        style: OutlinedButton.styleFrom(
          foregroundColor: EunoraTokens.teal600,
          backgroundColor: Colors.white.withValues(alpha: .72),
          side: BorderSide(color: EunoraTokens.teal500, width: 1.2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(25),
          ),
        ),
        child: Text(
          'Guardar para después',
          style: EunoraTypography.secondaryStyle.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
