import 'package:flutter/material.dart';

import '../../../shared/widgets/eunora_goal_picker.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../../home/domain/home_repository.dart';
import '../../goals/domain/goals_data.dart';
import '../domain/messages_interventions.dart';

/// Figma 03.13 · Estadísticas · Crear mensaje.
class EunoraAnalyticsMessageEditorPage extends StatefulWidget {
  const EunoraAnalyticsMessageEditorPage({
    super.key,
    required this.repository,
    required this.homeRepository,
    required this.goalsRepository,
    required this.onTabSelected,
    this.message,
  });
  final MessagesInterventionsRepository repository;
  final HomeRepository homeRepository;
  final GoalsRepository goalsRepository;
  final ValueChanged<int> onTabSelected;
  final EunoraMessage? message;
  @override
  State<EunoraAnalyticsMessageEditorPage> createState() =>
      _EunoraAnalyticsMessageEditorPageState();
}

class _EunoraAnalyticsMessageEditorPageState
    extends State<EunoraAnalyticsMessageEditorPage> {
  static const ink = Color(0xFF26385A),
      muted = Color(0xFF5F708F),
      teal = Color(0xFF176B66),
      purple = Color(0xFF8A78C7),
      intentionIcon = Color(0xFF4A9A86),
      goalIcon = Color(0xFF9B8548);

  TextStyle _text(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = ink,
  }) {
    return TextStyle(
      fontFamily: 'Inter',
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: 1.3,
    );
  }

  late final TextEditingController controller;
  final Set<EunoraMessageTrigger> triggers = {};
  List<EunoraGoal> goals = [];
  String? goalId, goalTitle, intentionId, intentionTitle;
  bool loading = true, saving = false;
  String? error;
  @override
  void initState() {
    super.initState();
    final m = widget.message;
    controller = TextEditingController(text: m?.text ?? '');
    if (m != null) {
      triggers.addAll(m.triggers);
      if (triggers.remove(EunoraMessageTrigger.intentionDrift)) {
        triggers.add(EunoraMessageTrigger.intervention);
      }
      goalId = m.goalId;
      goalTitle = m.goalTitle;
      intentionId = m.intentionId;
      intentionTitle = m.intentionTitle;
    } else {
      triggers.add(EunoraMessageTrigger.home);
    }
    _load();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final home = await widget.homeRepository.loadToday();
      final loaded = await widget.goalsRepository.loadGoals();
      if (!mounted) return;
      setState(() {
        goals = loaded;
        intentionId = home.currentIntention?.id;
        intentionTitle = home.currentIntention?.title;
        final matching = goals.where((g) => g.id == goalId);
        goalTitle ??= matching.isEmpty ? null : matching.first.title;
        loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _selectGoal() async {
    FocusScope.of(context).unfocus();
    try {
      final loaded = await widget.goalsRepository.loadGoals();
      if (!mounted) return;
      setState(() => goals = loaded);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudieron cargar los objetivos. Reintenta.'),
          ),
        );
      }
      return;
    }
    final picked = await showEunoraGoalPicker(
      context: context,
      goals: goals,
      selectedId: goalId,
      noneValue: '',
      keyPrefix: 'message_goal',
    );
    // null significa que el usuario cerró el selector sin elegir.
    // La cadena vacía es la acción explícita «Sin objetivo».
    if (!mounted || picked == null) return;
    setState(() {
      if (picked.isEmpty) {
        goalId = null;
        goalTitle = null;
      } else {
        final selected = goals.where((goal) => goal.id == picked);
        if (selected.isNotEmpty) {
          goalId = selected.first.id;
          goalTitle = selected.first.title;
        }
      }
    });
  }

  void _trigger(EunoraMessageTrigger t, bool v) => setState(() {
    if (v) {
      triggers.add(t);
    } else {
      triggers.remove(t);
    }
  });
  Future<void> _save() async {
    if (controller.text.trim().isEmpty || triggers.isEmpty) {
      setState(() => error = 'Escribe un mensaje y elige al menos un momento.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final old = widget.message;
      await widget.repository.saveMessage(
        EunoraMessage(
          id: old?.id ?? 'message-${DateTime.now().microsecondsSinceEpoch}',
          text: controller.text.trim(),
          triggers: Set.unmodifiable({
            ...triggers,
            if (triggers.contains(EunoraMessageTrigger.intervention))
              EunoraMessageTrigger.intentionDrift,
          }),
          active: old?.active ?? true,
          intentionId: intentionId,
          intentionTitle: intentionTitle,
          goalId: goalId,
          goalTitle: goalTitle,
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          error = 'No pudimos guardar el mensaje.';
        });
      }
    }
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
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 440),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _messageField(),
                                  const SizedBox(height: 16),

                                  _label('Intención relacionada'),
                                  const SizedBox(height: 8),
                                  _selection(
                                    intentionTitle ??
                                        (loading
                                            ? 'Cargando intención…'
                                            : 'Sin intención activa'),
                                    'assets/icons/features/compass.png',
                                    teal,
                                    null,
                                  ),

                                  const SizedBox(height: 16),
                                  _label(
                                    'Objetivo relacionado',
                                    optional: true,
                                  ),
                                  const SizedBox(height: 8),
                                  _selection(
                                    goalTitle ??
                                        (loading
                                            ? 'Cargando objetivos…'
                                            : 'Seleccionar objetivo'),
                                    'assets/icons/features/goal.png',
                                    EunoraTokens.amber700,
                                    _selectGoal,
                                    amber: true,
                                  ),

                                  const SizedBox(height: 18),
                                  _label('¿Cuándo puede aparecer?'),
                                  const SizedBox(height: 8),

                                  _triggerRow(
                                    EunoraMessageTrigger.home,
                                    'Mostrar en Inicio',
                                    'assets/icons/navigation/home.png',
                                  ),
                                  const SizedBox(height: 8),
                                  _triggerRow(
                                    EunoraMessageTrigger.intervention,
                                    'Usar durante una intervención',
                                    'assets/icons/features/intervention.png',
                                  ),

                                  const SizedBox(height: 12),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 18,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF7F5FF),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      'Puedes activar más de un momento. '
                                      'El mensaje solo aparecerá cuando '
                                      'corresponda.',
                                      style: _text(
                                        13,
                                        color: muted,
                                      ).copyWith(height: 1.4),
                                    ),
                                  ),

                                  if (error != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 10),
                                      child: Text(
                                        error!,
                                        style: _text(13, color: Colors.red),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton(
                          key: const ValueKey('message_save'),
                          onPressed: saving ? null : _save,
                          style: FilledButton.styleFrom(
                            backgroundColor: purple,
                            shape: const StadiumBorder(),
                          ),
                          child: saving
                              ? const SizedBox.square(
                                  dimension: 22,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  widget.message == null
                                      ? 'Guardar mensaje'
                                      : 'Guardar cambios',
                                  style: _text(
                                    14,
                                    weight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),

                SizedBox(
                  height: 56,
                  child: EunoraBottomNav(
                    selectedIndex: 2,
                    onDestinationSelected: (index) {
                      Navigator.of(context).popUntil((route) => route.isFirst);
                      widget.onTabSelected(index);
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(18, 22, 18, 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          key: const ValueKey('message_editor_back'),
          onTap: () => Navigator.maybePop(context),
          borderRadius: BorderRadius.circular(20),
          child: SizedBox(
            width: 28,
            height: 28,
            child: Center(
              child: Image.asset(
                'assets/icons/actions/back.png',
                width: 22,
                height: 22,
                fit: BoxFit.contain,
                color: ink,
                colorBlendMode: BlendMode.srcIn,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.arrow_back, size: 22, color: ink),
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
                widget.message == null ? 'Crear mensaje' : 'Editar mensaje',
                style: _text(20, weight: FontWeight.w600),
              ),
              const SizedBox(height: 3),
              Text(
                'Una frase que quieras recordar',
                style: _text(13, color: muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _messageField() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF7FC),
      border: Border.all(color: const Color(0xFFF8D5EA)),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Color(0xFFF8E4F0),
            shape: BoxShape.circle,
          ),
          child: Image.asset(
            'assets/icons/decorative/heart.png',
            width: 22,
            height: 22,
            fit: BoxFit.contain,
            color: EunoraTokens.pink600,
            colorBlendMode: BlendMode.srcIn,
            errorBuilder: (_, _, _) => const Icon(
              Icons.favorite_border,
              size: 22,
              color: EunoraTokens.pink600,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: TextField(
            key: const ValueKey('message_text'),
            controller: controller,
            minLines: 2,
            maxLines: 3,
            maxLength: 120,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Escribe una frase que quieras recordar…',
              hintStyle: _text(14, color: muted),
              border: InputBorder.none,
              counterText: '',
              isDense: true,
            ),
            style: _text(14, weight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );

  Widget _label(String t, {bool optional = false}) => Row(
    children: [
      Expanded(
        child: Text(t, style: _text(16, weight: FontWeight.w600)),
      ),
      if (optional) Text('Opcional', style: _text(12, color: muted)),
    ],
  );

  Widget _selection(
    String title,
    String iconAsset,
    Color tone,
    VoidCallback? tap, {
    bool amber = false,
  }) => Material(
    color: amber ? const Color(0xFFFFF9F0) : const Color(0xFFF0FBF8),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(
        color: amber ? const Color(0xFFEBC879) : const Color(0xFF9ADAC8),
      ),
    ),
    child: InkWell(
      onTap: tap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(11),
        child: Row(
          children: [
            Image.asset(
              iconAsset,
              width: 28,
              height: 28,
              fit: BoxFit.contain,
              color: amber ? goalIcon : intentionIcon,
              colorBlendMode: BlendMode.srcIn,
              errorBuilder: (_, _, _) => Icon(
                Icons.circle_outlined,
                size: 26,
                color: amber ? goalIcon : intentionIcon,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _text(14, weight: FontWeight.w600, color: tone),
              ),
            ),
            if (tap != null) const Icon(Icons.keyboard_arrow_down),
          ],
        ),
      ),
    ),
  );

  Widget _triggerRow(EunoraMessageTrigger t, String label, String iconAsset) {
    final on = triggers.contains(t);

    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
          color: on ? const Color(0xFF9ADAC8) : const Color(0xFFE4E9F0),
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Image.asset(
            iconAsset,
            width: 25,
            height: 25,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) =>
                const Icon(Icons.circle_outlined, color: ink, size: 25),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(label, style: _text(14))),
          Switch(
            key: ValueKey('message_trigger_${t.name}'),
            value: on,
            activeTrackColor: teal,
            onChanged: (v) => _trigger(t, v),
          ),
        ],
      ),
    );
  }
}
