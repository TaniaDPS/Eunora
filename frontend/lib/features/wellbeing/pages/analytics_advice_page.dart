import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../shared/widgets/eunora_bottom_nav.dart';

/// Consejos generales de Eunora; no se infieren del historial personal.
class EunoraAnalyticsAdvicePage extends StatefulWidget {
  const EunoraAnalyticsAdvicePage({
    super.key,
    required this.onTabSelected,
    this.advices = eunoraGeneralAdvices,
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
    this.didYouKnow,
    this.steps = const [],
  });

  final String id;
  final String title;
  final String description;
  final EunoraAdviceCategory category;
  final String? detail;
  final String? didYouKnow;
  final List<String> steps;

  String get iconAsset => switch (id) {
    'pause' => 'assets/icons/decorative/lotus.png',
    'focus' || 'single-task' => 'assets/icons/features/clock.png',
    'steps' => 'assets/icons/features/goal.png',
    'sleep' => 'assets/icons/decorative/moon.png',
    'wins' => 'assets/icons/wellbeing/situation.png',
    _ => 'assets/icons/features/goal.png',
  };
}

/// Ideas prácticas, no afirmaciones clínicas ni recomendaciones personalizadas.
const eunoraGeneralAdvices = <EunoraAdvice>[
  EunoraAdvice(
    id: 'pause',
    title: 'Date un momento para pausar',
    description: 'Prueba una pausa breve antes de empezar otra actividad.',
    category: EunoraAdviceCategory.wellbeing,
    detail: 'Una pausa no tiene que ser larga ni perfecta. La idea es crear un pequeño cambio de ritmo antes de pasar a otra actividad, para que puedas volver con más claridad y elegir qué hacer a continuación.',
    didYouKnow: 'Cambiar de contexto durante unos minutos puede ayudarte a notar cómo estás y a reducir la sensación de hacer todo de corrido. No reemplaza el descanso necesario ni funciona igual para todas las personas.',
    steps: [
      'Detén la actividad cuando termines un bloque o notes que tu atención bajó.',
      'Aléjate un momento de la pantalla: estírate, respira o mira por una ventana.',
      'Decide con calma si quieres retomar, cambiar de tarea o descansar más.',
    ],
  ),
  EunoraAdvice(
    id: 'focus',
    title: 'Reserva un momento de enfoque',
    description: 'Elige una actividad y un tiempo que te resulte cómodo.',
    category: EunoraAdviceCategory.focus,
    detail: 'Reservar un momento de enfoque significa proteger un espacio pequeño para una sola actividad. Empieza con una duración que puedas sostener y úsala como referencia, no como una exigencia.',
    didYouKnow: 'Las interrupciones obligan a reconstruir el contexto de lo que estabas haciendo. Agrupar avisos y elegir una sola tarea puede facilitar que vuelvas al punto en que estabas.',
    steps: [
      'Elige una tarea concreta y define qué sería un avance suficiente.',
      'Selecciona un bloque breve, por ejemplo 10, 25 o 30 minutos.',
      'Deja a mano una nota para anotar ideas que aparezcan sin cambiar de tarea.',
      'Al terminar, decide si continúas, haces una pausa o cierras por hoy.',
    ],
  ),
  EunoraAdvice(
    id: 'steps',
    title: 'Haz visible el primer paso',
    description: 'Divide un objetivo en acciones pequeñas y concretas.',
    category: EunoraAdviceCategory.habits,
    detail: 'Un objetivo se vuelve más manejable cuando puedes ver cuál es el siguiente paso. No necesitas resolverlo completo hoy: basta con transformar la intención en una acción que puedas empezar.',
    didYouKnow: 'Las acciones pequeñas reducen la fricción de empezar y hacen más visible el avance. El tamaño adecuado es el que te permite comenzar sin esperar a sentirte completamente preparado.',
    steps: [
      'Escribe el resultado que quieres conseguir en una frase sencilla.',
      'Divide ese resultado en una acción observable y concreta.',
      'Define cuándo o dónde podrías hacerla, sin llenar toda tu agenda.',
      'Cuando la termines, revisa cuál sería el siguiente paso más amable.',
    ],
  ),
  EunoraAdvice(
    id: 'sleep',
    title: 'Cuida el cierre de tu día',
    description:
        'Reserva, si quieres, un momento sin pantallas antes de dormir.',
    category: EunoraAdviceCategory.wellbeing,
    detail: 'Cerrar el día consiste en bajar el ritmo de forma gradual. Puedes preparar una transición que te resulte agradable, sin convertirla en una regla rígida ni en una prueba que debas cumplir.',
    didYouKnow: 'La luz intensa, el contenido estimulante y las notificaciones cerca de la hora de dormir pueden mantenerte más alerta. Un margen sin pantalla puede ayudar, aunque la duración adecuada depende de cada persona y de su rutina.',
    steps: [
      'Elige una hora aproximada para comenzar a cerrar tus pendientes.',
      'Silencia avisos o deja el teléfono fuera del alcance si te ayuda.',
      'Cambia a una actividad tranquila: leer, preparar el día siguiente o escuchar música.',
      'Si una noche no resulta, retoma la idea sin castigarte ni abandonar todo.',
    ],
  ),
  EunoraAdvice(
    id: 'wins',
    title: 'Reconoce los avances pequeños',
    description: 'Dedica un momento a revisar lo que pudiste hacer hoy.',
    category: EunoraAdviceCategory.habits,
    detail: 'Revisar un avance no es presumir ni calificarte. Es una forma de reconocer qué sí ocurrió, aprender de lo que fue difícil y elegir un próximo paso realista.',
    didYouKnow: 'Registrar avances concretos puede hacer más visible el esfuerzo que suele pasar desapercibido. También ayuda a ajustar un plan antes de que se vuelva demasiado exigente.',
    steps: [
      'Anota una cosa que sí pudiste hacer, aunque haya sido pequeña.',
      'Observa qué condición te ayudó: horario, lugar, compañía o pausa.',
      'Elige un ajuste sencillo para el próximo intento.',
      'Cierra la revisión sin convertirla en una lista de reproches.',
    ],
  ),
  EunoraAdvice(
    id: 'single-task',
    title: 'Una actividad a la vez',
    description: 'Elige una tarea y deja las demás para otro momento.',
    category: EunoraAdviceCategory.focus,
    detail: 'Hacer una actividad a la vez no significa ignorar todo lo demás. Significa dejar las otras tareas en un lugar confiable para que no tengas que resolverlas mentalmente mientras avanzas.',
    didYouKnow: 'Cada cambio de tarea tiene un costo de reinicio: necesitas recordar qué estabas haciendo y qué faltaba. Reducir esos cambios puede dejar más energía para el trabajo importante.',
    steps: [
      'Escoge una sola tarea para este bloque.',
      'Anota las demás en Agenda o en una lista breve.',
      'Trabaja hasta una pausa natural, sin perseguir la perfección.',
      'Revisa la lista después y elige conscientemente qué sigue.',
    ],
  ),
];

/// Alias conservado para los recorridos de demostración existentes.
const eunoraDemoAdvices = eunoraGeneralAdvices;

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
                                            'Ideas para probar',
                                            style: _style(
                                              14,
                                              weight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          'Información general',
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
                    'Ideas generales para tu día a día.',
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
                'Consejos generales',
                style: _style(
                  12,
                  color: const Color(0xFF8B7ED8),
                  weight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'No se basan en tus registros. Tú decides cuáles probar.',
                style: _style(11, color: _muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _filters() {
    const labels = ['Todos', 'Enfoque', 'Bienestar', 'Hábitos'];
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
          ? 'No hay consejos disponibles.'
          : 'No hay consejos en esta categoría.',
      textAlign: TextAlign.center,
      style: _style(11, color: _muted),
    ),
  );

  void _showDetail(EunoraAdvice item) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EunoraAdviceDetailPage(
          advice: item,
          onTabSelected: widget.onTabSelected,
        ),
      ),
    );
  }
}

/// Lectura completa de un consejo general. No usa datos personales ni
/// pretende sustituir orientación profesional.
class EunoraAdviceDetailPage extends StatelessWidget {
  const EunoraAdviceDetailPage({
    super.key,
    required this.advice,
    required this.onTabSelected,
  });

  final EunoraAdvice advice;
  final ValueChanged<int> onTabSelected;

  static const _bg = Color(0xFFF7FAF9);
  static const _ink = Color(0xFF102A31);
  static const _muted = Color(0xFF667980);
  static const _teal = Color(0xFF176B66);
  static const _border = Color(0xFFD7E4E0);

  String get _categoryLabel => switch (advice.category) {
    EunoraAdviceCategory.focus => 'ENFOQUE',
    EunoraAdviceCategory.wellbeing => 'BIENESTAR',
    EunoraAdviceCategory.habits => 'HÁBITOS Y OBJETIVOS',
  };

  TextStyle _style(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color? color,
  }) => EunoraTypography.bodyStyle.copyWith(
    fontSize: size,
    fontWeight: weight,
    color: color ?? _ink,
    height: 1.38,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _bg,
    body: Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: Opacity(
              opacity: .18,
              child: Image.asset(
                'assets/images/backgrounds/02_botanical_background_analytic.png',
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
        SafeArea(
          child: Column(
            children: [
              _header(context),
              Expanded(
                child: SingleChildScrollView(
                  key: const ValueKey('advice_detail_scroll'),
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: _content(),
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 56,
                child: EunoraBottomNav(
                  selectedIndex: 2,
                  onDestinationSelected: onTabSelected,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _header(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 20, 18, 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 28,
          height: 34,
          child: InkWell(
            key: const ValueKey('advice_detail_back'),
            onTap: () => Navigator.of(context).maybePop(),
            child: Image.asset(
              'assets/icons/actions/back.png',
              width: 22,
              height: 22,
              fit: BoxFit.contain,
              colorBlendMode: BlendMode.srcIn,
              errorBuilder: (_, _, _) => const Icon(Icons.arrow_back, size: 22),
            ),
          ),
        ),
        const SizedBox(width: 17),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Consejo de Eunora',
                style: _style(20, weight: FontWeight.w600),
              ),
              const SizedBox(height: 3),
              Text(
                'Una idea para probar a tu propio ritmo.',
                style: _style(14, color: _muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _content() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        _categoryLabel,
        style: _style(11, weight: FontWeight.w600, color: _teal),
      ),
      const SizedBox(height: 5),
      Text(advice.title, style: _style(24, weight: FontWeight.w700)),
      const SizedBox(height: 10),
      Text(
        advice.detail ?? advice.description,
        style: _style(15, color: _muted),
      ),
      if (advice.didYouKnow != null) ...[
        const SizedBox(height: 18),
        _highlight('¿Sabías que?', advice.didYouKnow!),
      ],
      if (advice.steps.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text(
          'Cómo puedes probarlo',
          style: _style(17, weight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < advice.steps.length; i++) ...[
          _step(i + 1, advice.steps[i]),
          if (i != advice.steps.length - 1) const SizedBox(height: 9),
        ],
      ],
      const SizedBox(height: 20),
      _highlight(
        'Recuerda',
        'Es una orientación general, no una obligación ni una evaluación personal. Quédate con lo que te resulte útil y adapta la idea a tu realidad.',
        soft: true,
      ),
    ],
  );

  Widget _highlight(String title, String text, {bool soft = false}) =>
      Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: soft ? Colors.white : const Color(0xFFEEE9FF),
          border: Border.all(color: soft ? _border : const Color(0xFFDED6FF)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: _style(
                14,
                weight: FontWeight.w600,
                color: soft ? _teal : const Color(0xFF7165BE),
              ),
            ),
            const SizedBox(height: 6),
            Text(text, style: _style(13, color: _muted)),
          ],
        ),
      );

  Widget _step(int number, String text) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: Color(0xFFDDF4ED),
          shape: BoxShape.circle,
        ),
        child: Text(
          '$number',
          style: _style(12, weight: FontWeight.w700, color: _teal),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(text, style: _style(14, color: _ink)),
      ),
    ],
  );
}
