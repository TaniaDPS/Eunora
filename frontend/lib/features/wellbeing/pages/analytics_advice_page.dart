import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../shared/widgets/eunora_bottom_nav.dart';

/// Vista 03.7 de Figma. Las recomendaciones se reciben desde la pantalla
/// anterior; no se interpreta el texto de demo como si fueran datos reales.
class EunoraAnalyticsAdvicePage extends StatefulWidget {
  const EunoraAnalyticsAdvicePage({
    super.key,
    required this.onTabSelected,
    this.advices = const [],
  });

  final ValueChanged<int> onTabSelected;
  final List<EunoraAdvice> advices;

  @override
  State<EunoraAnalyticsAdvicePage> createState() => _AdvicePageState();
}

enum EunoraAdviceCategory { focus, wellbeing, habits }

class EunoraAdvice {
  const EunoraAdvice({
    required this.id,
    required this.title,
    required this.description,
    required this.category,
    this.detail,
  });

  final String id;
  final String title;
  final String description;
  final EunoraAdviceCategory category;
  final String? detail;

  String get iconAsset => switch (id) {
    'pause' => 'assets/icons/decorative/lotus.png',
    'focus' => 'assets/icons/features/clock.png',
    'steps' => 'assets/icons/features/goal.png',
    'sleep' => 'assets/icons/decorative/moon.png',
    'wins' => 'assets/icons/wellbeing/situation.png',
    _ => 'assets/icons/features/goal.png',
  };
}

/// El contenido de Figma es un conjunto de ejemplo, no registros de la persona.
const eunoraDemoAdvices = <EunoraAdvice>[
  EunoraAdvice(
    id: 'pause',
    title: 'Empieza con una pausa breve',
    description: 'Meditar antes de comenzar suele ayudarte a avanzar.',
    category: EunoraAdviceCategory.wellbeing,
    detail: 'Prueba una pausa consciente antes de comenzar una actividad importante. Observa cómo te sientes y decide si te resulta útil.',
  ),
  EunoraAdvice(
    id: 'focus',
    title: 'Protege tu mejor horario de enfoque',
    description: 'Tu concentración suele subir entre las 09:00 y 11:00.',
    category: EunoraAdviceCategory.focus,
    detail: 'Reserva el horario en que normalmente te concentras mejor para las tareas que requieren más atención. Esta sugerencia depende de tus registros.',
  ),
  EunoraAdvice(
    id: 'steps',
    title: 'Haz visible el primer paso',
    description: 'Dividir un objetivo puede reducir la sensación de carga.',
    category: EunoraAdviceCategory.habits,
    detail:
        'Elige una primera acción pequeña y concreta para tu próximo objetivo.',
  ),
  EunoraAdvice(
    id: 'sleep',
    title: 'Cuida el cierre de tu día',
    description: 'Alejarte de las pantallas puede favorecer tu descanso.',
    category: EunoraAdviceCategory.wellbeing,
    detail:
        'Considera reservar un momento sin pantallas antes de irte a dormir.',
  ),
  EunoraAdvice(
    id: 'wins',
    title: 'Reconoce también los avances pequeños',
    description: 'Celebrarlos ayuda a sostener tus hábitos con más calma.',
    category: EunoraAdviceCategory.habits,
    detail:
        'Reconoce las acciones que sí pudiste completar, aunque sean pequeñas.',
  ),
];

class _AdvicePageState extends State<EunoraAnalyticsAdvicePage> {
  static const _ink = Color(0xFF102A31);
  static const _muted = Color(0xFF667980);
  static const _border = Color(0xFFD7E4E0);
  static const _teal = Color(0xFF176B66);

  int _filter = 0;

  List<EunoraAdvice> get _visible {
    if (_filter == 0) return widget.advices;
    final category = EunoraAdviceCategory.values[_filter - 1];
    return widget.advices.where((item) => item.category == category).toList();
  }

  TextStyle _style(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = _ink,
  }) {
    final fontSize = switch (size) {
      >= 20 => size,
      >= 16 => 20.0,
      >= 14 => 16.0,
      >= 11 => 14.0,
      >= 10 => 13.0,
      _ => 12.0,
    };

    return EunoraTypography.bodyStyle.copyWith(
      fontSize: fontSize,
      fontWeight: weight,
      color: color,
      height: 1.3,
    );
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFFF7FAF9);

    return Scaffold(
      backgroundColor: bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.20,
                child: Image.asset(
                  'assets/images/backgrounds/02_botanical_background_analytic.png',
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.55, 0.85, 1.0],
                    colors: [
                      bg.withValues(alpha: 0.10),
                      bg.withValues(alpha: 0.0),
                      bg.withValues(alpha: 0.85),
                      bg,
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      _header(),
                      Expanded(
                        child: SingleChildScrollView(
                          key: const ValueKey('advice_scroll'),
                          physics: const ClampingScrollPhysics(),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 440),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  18,
                                  0,
                                  18,
                                  20,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _intro(),
                                    const SizedBox(height: 12),
                                    _filters(),
                                    const SizedBox(height: 12),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            'Recomendados ahora',
                                            style: _style(
                                              14,
                                              weight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          'Según tus registros',
                                          style: _style(12, color: _muted),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    if (_visible.isEmpty)
                                      _empty()
                                    else
                                      for (final item in _visible) ...[
                                        _adviceCard(item),
                                        const SizedBox(height: 12),
                                      ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 56,
                  child: EunoraBottomNav(
                    selectedIndex: 2,
                    onDestinationSelected: widget.onTabSelected,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 28,
              height: 34,
              child: InkWell(
                key: const ValueKey('advice_back'),
                onTap: () => Navigator.of(context).maybePop(),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Image.asset(
                    'assets/icons/actions/back.png',
                    width: 22,
                    height: 22,
                    fit: BoxFit.contain,
                    colorBlendMode: BlendMode.srcIn,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.arrow_back, size: 22, color: _ink),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 17),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Consejos de Eunora',
                    key: const ValueKey('advice_title'),
                    style: _style(16, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Ideas pequeñas, basadas en lo que vas registrando.',
                    maxLines: 2,
                    style: _style(11, color: _muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _intro() => Container(
    key: const ValueKey('advice_intro'),
    constraints: const BoxConstraints(minHeight: 82),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFEEE9FF),
      border: Border.all(color: const Color(0xFFDED6FF)),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),

          child: Image.asset(
            'assets/icons/decorative/sparkles.png',
            width: 26,
            height: 26,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Icon(
              Icons.auto_awesome_outlined,
              size: 26,
              color: Color(0xFF8B7ED8),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Sugerencias pensadas para ti',
                style: _style(
                  12,
                  color: const Color(0xFF8B7ED8),
                  weight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'Nacen de tus patrones recientes. Tú decides cuáles probar.',
                style: _style(11, color: _muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _filters() {
    const labels = ['Para ti', 'Enfoque', 'Bienestar', 'Hábitos'];
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0) const SizedBox(width: 7),
          Expanded(
            child: Material(
              color: _filter == i ? _teal : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(
                  color: _filter == i ? _teal : const Color(0xFFE4E9F0),
                ),
              ),
              child: InkWell(
                key: ValueKey('advice_filter_$i'),
                onTap: () => setState(() => _filter = i),
                borderRadius: BorderRadius.circular(18),
                child: SizedBox(
                  height: 40,
                  child: Center(
                    child: Text(
                      labels[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _style(
                        10,
                        weight: FontWeight.w500,
                        color: _filter == i ? Colors.white : _muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _adviceCard(EunoraAdvice item) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('advice_card_${item.id}'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => _showDetail(item),
        child: Container(
          constraints: const BoxConstraints(minHeight: 96),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _border),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: Color(0xFFE7F0FC),
                  shape: BoxShape.circle,
                ),
                child: Image.asset(
                  item.iconAsset,
                  width: 27,
                  height: 27,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.auto_awesome_outlined,
                    size: 27,
                    color: Color(0xFF26385A),
                  ),
                ),
              ),

              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _style(12, weight: FontWeight.w500),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.description,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: _style(10, color: _muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              const Icon(Icons.chevron_right, color: _muted, size: 18),
            ],
          ),
        ),
      ),
    );
  }

  Widget _empty() => Container(
    key: const ValueKey('advice_empty'),
    padding: const EdgeInsets.symmetric(vertical: 25, horizontal: 16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: _border),
    ),
    child: Text(
      widget.advices.isEmpty
          ? 'Aún no hay sugerencias basadas en tus registros.'
          : 'No hay sugerencias en esta categoría.',
      textAlign: TextAlign.center,
      style: _style(11, color: _muted),
    ),
  );

  void _showDetail(EunoraAdvice item) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.title, style: _style(16, weight: FontWeight.w600)),
              const SizedBox(height: 10),
              Text(
                item.detail ?? item.description,
                style: _style(12, color: _muted),
              ),
              const SizedBox(height: 12),
              Text(
                'Puedes probar esta idea si te resulta útil; no es una obligación.',
                style: _style(10, color: _muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
