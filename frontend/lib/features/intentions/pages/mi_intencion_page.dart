import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';

import '../domain/intention_catalog.dart';
import '../domain/intention_repository.dart';

/// Figma 01.1 · Inicio · Mi intención (nodo 314:8).
/// Cinco áreas y únicamente sugerencias predeterminadas. Demo en memoria.
class EunoraMiIntencionPage extends StatefulWidget {
  const EunoraMiIntencionPage({super.key, required this.repository});

  final IntentionRepository repository;

  @override
  State<EunoraMiIntencionPage> createState() => _EunoraMiIntencionPageState();
}

class _EunoraMiIntencionPageState extends State<EunoraMiIntencionPage> {
  static const _ink = Color(0xFF102A31);
  static const _muted = Color(0xFF5F708F);
  static const _purple = Color(0xFF8B7ED8);
  static const _purpleDark = Color(0xFF574B96);
  static const _purpleLight = Color(0xFFF7F5FF);
  static const _border = Color(0xFFE4E9F0);
  static const _teal = Color(0xFF176B66);

  static const _icons = <String, String>{
    'redes': 'assets/icons/features/clock.png',
    'enfoque': 'assets/icons/features/book.png',
    'descanso': 'assets/icons/decorative/moon.png',
    'organizacion': 'assets/icons/features/goal.png',
    'bienestar': 'assets/icons/decorative/lotus.png',
  };

  String _selectedAreaId = 'redes';
  final Map<String, int> _selectedIndexByArea = {};
  IntentionSelection? _activeSelection;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  IntentionArea get _area => findIntentionArea(_selectedAreaId)!;
  int get _selectedIndex => _selectedIndexByArea[_selectedAreaId] ?? 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final active = await widget.repository.loadSelection();
      if (!mounted) return;
      setState(() {
        _activeSelection = active;
        final area = active == null
            ? null
            : findIntentionArea(active.categoryId);
        if (area != null) {
          final index = area.suggestions.indexOf(active!.title ?? '');
          if (index >= 0) {
            _selectedAreaId = area.id;
            _selectedIndexByArea[area.id] = index;
          }
        }
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'No pudimos recuperar tu intención.';
      });
    }
  }

  void _changeArea(String id) {
    if (_loading || _saving || id == _selectedAreaId) return;
    setState(() {
      _selectedAreaId = id;
      _error = null;
    });
  }

  void _selectSuggestion(int index) {
    if (_loading || _saving) return;
    setState(() {
      _selectedIndexByArea[_selectedAreaId] = index;
      _error = null;
    });
  }

  Future<void> _choose() async {
    if (_loading || _saving) return;
    final selection = IntentionSelection(
      categoryId: _selectedAreaId,
      title: _area.suggestions[_selectedIndex],
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.saveSelection(selection);
      if (!mounted) return;
      setState(() => _activeSelection = selection);
      final navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.pop(true);
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Intención elegida.')));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No pudimos elegir la intención.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _areaTile(IntentionArea area) {
    final selected = _selectedAreaId == area.id;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: ValueKey('intention_area_${area.id}'),
        onTap: () => _changeArea(area.id),
        borderRadius: BorderRadius.circular(11),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          constraints: const BoxConstraints(minHeight: 46),
          decoration: BoxDecoration(
            color: selected ? _purpleLight : Colors.white,
            border: Border.all(
              color: selected ? const Color(0xFFC8BFFF) : _border,
            ),
            borderRadius: BorderRadius.circular(11),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7),
          child: Row(
            children: [
              Image.asset(
                _icons[area.id]!,
                width: 20,
                height: 20,
                fit: BoxFit.contain,
                color: _ink,
                colorBlendMode: BlendMode.srcIn,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  area.label,
                  style: EunoraTypography.captionStyle.copyWith(
                    color: Colors.black,
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: selected ? _purple : const Color(0xFFDCE4EE),
                size: 17,
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _isCurrentSuggestion(String title) =>
      _activeSelection?.categoryId == _selectedAreaId &&
      _activeSelection?.title == title;

  Widget _currentBadge() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: const Color(0xFFEEE9FF),
      borderRadius: BorderRadius.circular(50),
    ),
    child: Text(
      'Actual',
      style: EunoraTypography.captionStyle.copyWith(color: _purpleDark),
    ),
  );

  Widget _suggestionTile(int index) {
    final selected = _selectedIndex == index;
    final title = _area.suggestions[index];
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: ValueKey('intention_suggestion_$index'),
        onTap: () => _selectSuggestion(index),
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          constraints: const BoxConstraints(minHeight: 46),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? _purpleLight : Colors.white,
            border: Border.all(
              color: selected ? const Color(0xFFC8BFFF) : _border,
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 20,
                color: selected ? _purple : const Color(0xFFDCE4EE),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: EunoraTypography.captionStyle.copyWith(
                    fontWeight: FontWeight.w500,
                    color: selected ? _purpleDark : const Color(0xFF2E446B),
                  ),
                ),
              ),
              if (_isCurrentSuggestion(title)) ...[
                const SizedBox(width: 5),
                _currentBadge(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _explanation() => Container(
    decoration: BoxDecoration(
      color: const Color(0xFFF0FBF8),
      border: Border.all(color: const Color(0xFF9ADAC8)),
      borderRadius: BorderRadius.circular(16),
    ),
    padding: const EdgeInsets.all(12),
    child: Row(
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xFFDDF4EC),
          ),
          padding: const EdgeInsets.all(8),
          child: Image.asset(
            'assets/icons/features/compass.png',
            fit: BoxFit.contain,
            color: _teal,
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '¿Qué es una intención?',
                style: EunoraTypography.cardTitleStyle.copyWith(color: _teal),
              ),
              const SizedBox(height: 4),
              Text(
                'Es la dirección que quieres cuidar en tu día a día.',
                style: EunoraTypography.captionStyle.copyWith(color: _muted),
              ),
              const SizedBox(height: 4),
              Text(
                'No es una meta que debas cumplir, sino una guía que ayuda a '
                'Eunora a adaptar tus mensajes, intervenciones y consejos.',
                style: EunoraTypography.captionStyle.copyWith(
                  color: const Color(0xFF237E78),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _areaChoices() => LayoutBuilder(
    builder: (context, constraints) {
      // Dos filas de dos áreas. Bienestar queda centrada en una tercera fila
      // con el mismo ancho que las demás etiquetas, no estirada al 100%.
      final halfWidth = (constraints.maxWidth - 6) / 2;
      return Column(
        children: [
          Row(
            children: [
              Expanded(child: _areaTile(intentionAreas[0])),
              const SizedBox(width: 6),
              Expanded(child: _areaTile(intentionAreas[1])),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: _areaTile(intentionAreas[2])),
              const SizedBox(width: 6),
              Expanded(child: _areaTile(intentionAreas[3])),
            ],
          ),
          const SizedBox(height: 6),
          Center(
            child: SizedBox(
              key: const ValueKey('intention_centered_bienestar'),
              width: halfWidth,
              child: _areaTile(intentionAreas[4]),
            ),
          ),
        ],
      );
    },
  );

  Widget _infoNote() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFFEEE9FF),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        Image.asset(
          'assets/icons/features/info.png',
          width: 24,
          height: 24,
          fit: BoxFit.contain,
          color: _purpleDark,
          colorBlendMode: BlendMode.srcIn,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Eunora adaptará mensajes, intervenciones y consejos a esta elección.',
            style: EunoraTypography.captionStyle.copyWith(
              color: const Color(0xFF26385A),
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF9FC),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/images/backgrounds/07_botanical_background.png',
              fit: BoxFit.cover,
              alignment: Alignment.center,
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: _loading
                      ? const Center(
                          child: CircularProgressIndicator(color: _purple),
                        )
                      : SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(18, 17, 18, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  IconButton(
                                    key: const ValueKey('intention_back'),
                                    onPressed: () =>
                                        Navigator.of(context).maybePop(),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 26,
                                      minHeight: 32,
                                    ),
                                    icon: const Icon(
                                      Icons.arrow_back,
                                      size: 23,
                                      color: _ink,
                                    ),
                                    tooltip: 'Volver',
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Mi intención',
                                          style: EunoraTypography.pageTitleStyle
                                              .copyWith(color: _ink),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          'Elige la dirección que quieres cuidar.',
                                          style: EunoraTypography.secondaryStyle
                                              .copyWith(color: _muted),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 15),
                              _explanation(),
                              const SizedBox(height: 13),
                              Text(
                                '¿Qué área quieres cuidar?',
                                style: EunoraTypography.sectionTitleStyle
                                    .copyWith(color: _ink),
                              ),
                              const SizedBox(height: 10),
                              _areaChoices(),
                              const SizedBox(height: 14),
                              Text(
                                'Elige la intención que más te represente',
                                style: EunoraTypography.sectionTitleStyle
                                    .copyWith(color: _ink),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Selecciona una de las sugerencias de esta área.',
                                style: EunoraTypography.captionStyle.copyWith(
                                  color: _muted,
                                ),
                              ),
                              const SizedBox(height: 16),
                              for (
                                var index = 0;
                                index < _area.suggestions.length;
                                index++
                              ) ...[
                                _suggestionTile(index),
                                const SizedBox(height: 8),
                              ],
                              const SizedBox(height: 3),
                              _infoNote(),
                              if (_error != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  _error!,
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
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 17),
                  child: SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton(
                      key: const ValueKey('intention_choose'),
                      onPressed: _loading || _saving ? null : _choose,
                      style: FilledButton.styleFrom(
                        backgroundColor: _purple,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: Text(
                        _saving ? 'Seleccionando…' : 'Elegir intención',
                        style: EunoraTypography.bodyStyle.copyWith(
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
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
}
