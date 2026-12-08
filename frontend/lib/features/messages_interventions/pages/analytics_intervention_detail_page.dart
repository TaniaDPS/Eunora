import '../../pause/pages/pause_catalog_page.dart';
import '../../pause/models/pause_models.dart';
import '../../../core/api/api_pause_executions.dart';

import 'package:flutter/material.dart';

import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../../../core/theme/eunora_tokens.dart';
import '../domain/messages_interventions.dart';
import '../widgets/context_support_card.dart';

/// Figma 03.15 · Estadísticas · Detalle de intervención.
class EunoraAnalyticsInterventionDetailPage extends StatefulWidget {
  const EunoraAnalyticsInterventionDetailPage({
    super.key,
    this.pauseExecutions,
    this.requireCurrentDelivery = false,
    required this.intervention,
    required this.repository,
    required this.onTabSelected,
  });
  final EunoraIntervention intervention;
  final MessagesInterventionsRepository repository;
  final ApiPauseExecutions? pauseExecutions;
  final bool requireCurrentDelivery;
  final ValueChanged<int> onTabSelected;
  @override
  State<EunoraAnalyticsInterventionDetailPage> createState() =>
      _EunoraAnalyticsInterventionDetailPageState();
}

class _EunoraAnalyticsInterventionDetailPageState
    extends State<EunoraAnalyticsInterventionDetailPage> {
  static const ink = Color(0xFF2E446B),
      muted = Color(0xFF5F708F),
      purple = Color(0xFF8A78C7),
      teal = Color(0xFF176B66);
  TextStyle _text(
    double fontSize, {
    FontWeight weight = FontWeight.w400,
    Color color = ink,
  }) => TextStyle(
    fontFamily: 'Inter',
    fontSize: fontSize,
    fontWeight: weight,
    color: color,
    height: 1.3,
  );

  bool busy = false;
  bool loading = false, pending = false, failed = false;
  bool canDiscard = false;
  bool _deliveryAvailable = false;
  String? error;
  EunoraIntervention? _current;
  EunoraIntervention get item => _current ?? widget.intervention;
  String get status => item.status.label;
  bool get _demo => item.strategyName == 'defense_demo';

  @override
  void initState() {
    super.initState();
    if (widget.repository.usesServerInterventions) {
      loading = true;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final waiting = await widget.repository.hasPendingInterventionAction(
        item.id,
      );
      if (!mounted) return;
      setState(() => pending = waiting);
      final discardable = await widget.repository.canDiscardRejectedResponse(
        item.id,
      );
      if (!mounted) return;
      setState(() => canDiscard = discardable);
      final fresh = await widget.repository.loadIntervention(item.id);
      final eligible =
          !widget.requireCurrentDelivery ||
          (!waiting &&
              fresh.canRespondAt(DateTime.now()) &&
              await widget.repository.loadDeliverableIntervention(fresh.id) !=
                  null);
      if (mounted) {
        setState(() {
          _current = fresh;
          _deliveryAvailable = eligible;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          failed = true;
          error ??= 'No pudimos cargar la sugerencia. Inténtalo nuevamente.';
        });
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'No pudimos guardar tu elección. Inténtalo nuevamente.',
        );
      }
    } finally {
      if (mounted) {
        await _load();
        if (mounted) setState(() => busy = false);
      }
    }
  }

  bool get _available => !busy && !loading && !failed && !pending;

  String _date(DateTime value) {
    final local = value.toLocal();
    final time =
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    return '${local.day}/${local.month} · $time';
  }

  String get _friendlyReason => _demo
      ? 'Solicitaste esta demostración para la intención que elegiste.'
      : item.strategyName == 'user_requested'
      ? 'Tú solicitaste esta sugerencia para la intención elegida.'
      : switch (item.reasonCode) {
          'recreational_daily_limit_reached' =>
            'Llegaste al tiempo de uso recreativo que elegiste cuidar.',
          'rest_usage_minimum_reached' => 'Has usado el teléfono durante el horario que reservaste para descansar.',
          'category_divergence' => 'Tu uso del teléfono parece haberse alejado de la actividad que elegiste.',
          _ => 'Eunora tuvo en cuenta tu actividad y tus preferencias para ofrecerte apoyo.',
        };

  String _actionLabel(EunoraInterventionStatus action) => switch (action) {
    EunoraInterventionStatus.accepted =>
      item.recommendedExerciseId != null
          ? 'Aceptar pausa'
          : 'Aceptar sugerencia',
    EunoraInterventionStatus.postponed => 'Recordarme en 10 minutos',
    EunoraInterventionStatus.dismissed => 'Ahora no',
    EunoraInterventionStatus.rejected => 'No quiero esta sugerencia',
    _ => 'Continuar con mi uso actual',
  };

  Future<void> _respond(EunoraInterventionStatus action) async {
    if (!_available ||
        !item.canRespondAt(DateTime.now()) ||
        (widget.requireCurrentDelivery && !_deliveryAvailable)) {
      return;
    }
    await _act(() async {
      if (widget.requireCurrentDelivery) {
        final fresh = await widget.repository.loadDeliverableIntervention(
          item.id,
        );
        if (!mounted) return;
        if (fresh == null) {
          setState(() {
            _deliveryAvailable = false;
            error = 'La sugerencia ya no está disponible.';
          });
          return;
        }
      }
      await widget.repository.updateIntervention(
        item.copyWith(
          status: action,
          postponedUntil: action == EunoraInterventionStatus.postponed
              ? DateTime.now().add(const Duration(minutes: 10))
              : null,
        ),
      );
    });
  }

  Future<void> _otherActions() async {
    final action = await showModalBottomSheet<EunoraInterventionStatus>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '¿Qué prefieres hacer?',
                style: _text(18, weight: FontWeight.w600),
              ),
              for (final action in [
                EunoraInterventionStatus.dismissed,
                EunoraInterventionStatus.rejected,
                EunoraInterventionStatus.intentionalUse,
              ])
                ListTile(
                  key: Key('intervention-action-${action.name}'),
                  title: Text(_actionLabel(action)),
                  onTap: () => Navigator.pop(sheetContext, action),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
    if (mounted && action != null) await _respond(action);
  }

  String _ratingLabel(String rating) => switch (rating) {
    'useful' => 'Me ayudó',
    'not_useful' => 'No me ayudó',
    _ => 'No correspondía',
  };

  List<String> get _friendlyInformationItems {
    if (_demo) {
      return const [
        'La intención elegida. No se utilizó información de uso ni se enviaron datos al servidor.',
      ];
    }
    if (item.strategyName == 'user_requested') {
      return const [
        'La intención que elegiste al solicitar la sugerencia.',
        'Se vinculó un registro de uso existente, pero no se evaluó tu comportamiento ni se revisó el contenido de tus aplicaciones.',
      ];
    }
    final values = <String>{
      ...item.usedInformation
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty),
    };
    if (widget.repository.usesServerInterventions) {
      values.add(
        'La intención que elegiste y cómo quieres que Eunora te acompañe.',
      );
      switch (item.reasonCode) {
        case 'recreational_daily_limit_reached':
          values.add('El tiempo que llevas usando apps recreativas.');
          break;
        case 'rest_usage_minimum_reached':
          values.add('El horario que reservaste para descansar.');
          break;
        case 'category_divergence':
          values.add(
            'La actividad que estás usando y si se aleja de lo que querías cuidar.',
          );
          break;
        default:
          values.add('Tu actividad general y tus preferencias de bienestar.');
      }
      values.add(
        'Eunora no revisa el contenido de tus mensajes, videos ni conversaciones.',
      );
    }
    return values.toList(growable: false);
  }

  Future<void> _feedback(String rating) async {
    if (!_available) return;
    await _act(
      () => widget.repository.saveInterventionFeedback(
        item.id,
        rating,
        rating == 'incorrect',
      ),
    );
  }

  Future<void> _openPause() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => EunoraPauseCatalogPage(
          api: widget.pauseExecutions,
          interventionId: item.id,
          recommendedKind: switch (item.recommendedExerciseId) {
            'screenBreak' => PauseKind.screenBreak,
            'breathing' => PauseKind.breathing,
            _ => null,
          },
        ),
      ),
    );
    if (mounted) {
      setState(() => loading = true);
      await _load();
    }
  }

  Widget _primary(String label, VoidCallback? onPressed, {Key? key}) =>
      FilledButton(
        key: key,
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF7165BE),
          minimumSize: const Size.fromHeight(48),
          shape: const StadiumBorder(),
        ),
        child: Text(label, textAlign: TextAlign.center),
      );

  Widget _secondaryActionButton({
    required Key key,
    required String label,
    required VoidCallback? onPressed,
    IconData? icon,
  }) => OutlinedButton.icon(
    key: key,
    onPressed: onPressed,
    icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 18),
    label: Text(label, textAlign: TextAlign.center),
    style: OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(48),
      side: const BorderSide(color: Color(0xFFD6DDF0)),
      foregroundColor: ink,
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    ),
  );

  Widget _feedbackOption(String rating) {
    final selected = item.feedbackRating == rating;
    return Expanded(
      child: OutlinedButton(
        key: Key('intervention-feedback-$rating'),
        onPressed: _available ? () => _feedback(rating) : null,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          backgroundColor: selected ? const Color(0xFFF2EEFF) : Colors.white,
          side: BorderSide(
            color: selected ? purple : const Color(0xFFD6DDF0),
            width: selected ? 1.4 : 1,
          ),
          foregroundColor: selected ? purple : ink,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        ),
        child: Text(
          _ratingLabel(rating),
          textAlign: TextAlign.center,
          style: _text(
            13,
            weight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? purple : ink,
          ),
        ),
      ),
    );
  }

  Widget _feedbackCard() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: const Color(0xFFE4E9F0)),
      borderRadius: BorderRadius.circular(18),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0A2E446B),
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '¿Cómo te resultó esta sugerencia?',
          style: _text(16, weight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          'Tu respuesta ayuda a que Eunora te acompañe mejor la próxima vez.',
          style: _text(13, color: muted),
        ),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _feedbackOption('useful'),
              const SizedBox(width: 8),
              _feedbackOption('not_useful'),
              const SizedBox(width: 8),
              _feedbackOption('incorrect'),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _serverActions() {
    final canRespond = item.canRespondAt(DateTime.now());
    final accepted = item.status == EunoraInterventionStatus.accepted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (loading || busy) const LinearProgressIndicator(),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              error!,
              key: const Key('intervention-error'),
              style: _text(14),
            ),
          ),
        if (pending) ...[
          _section(
            'Estamos confirmando tu elección',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tu respuesta está guardada en este teléfono. Cuando quieras, puedes volver a enviarla.',
                  style: _text(14, color: muted),
                ),
                const SizedBox(height: 12),
                _primary(
                  'Reintentar',
                  busy || loading
                      ? null
                      : () => _act(
                          () => widget.repository.retryInterventionAction(
                            item.id,
                          ),
                        ),
                  key: const Key('intervention-retry'),
                ),
                if (canDiscard) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    key: const Key('intervention-discard-rejected'),
                    onPressed: busy || loading
                        ? null
                        : () => _act(
                            () => widget.repository.discardRejectedResponse(
                              item.id,
                            ),
                          ),
                    child: const Text('Elegir otra respuesta'),
                  ),
                ],
              ],
            ),
          ),
        ] else if (failed) ...[
          _primary('Reintentar', busy ? null : () => _act(() async {})),
        ] else if (canRespond &&
            widget.requireCurrentDelivery &&
            !_deliveryAvailable &&
            !loading) ...[
          const Text('La sugerencia ya no está disponible.'),
          _primary(
            'Actualizar sugerencia',
            busy ? null : () => _act(() async {}),
          ),
        ] else if (canRespond) ...[
          _primary(
            _actionLabel(EunoraInterventionStatus.accepted),
            _available
                ? () => _respond(EunoraInterventionStatus.accepted)
                : null,
            key: const Key('intervention-action-accepted'),
          ),
          const SizedBox(height: 10),
          _secondaryActionButton(
            key: const Key('intervention-action-postponed'),
            label: _actionLabel(EunoraInterventionStatus.postponed),
            onPressed: _available
                ? () => _respond(EunoraInterventionStatus.postponed)
                : null,
            icon: Icons.schedule_outlined,
          ),
          const SizedBox(height: 10),
          _secondaryActionButton(
            key: const Key('intervention-other-actions'),
            label: 'Más opciones',
            onPressed: _available ? _otherActions : null,
            icon: Icons.more_horiz,
          ),
        ] else if (item.status == EunoraInterventionStatus.postponed &&
            item.postponedUntil != null) ...[
          _section(
            'Sugerencia pospuesta',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pospuesta hasta ${_date(item.postponedUntil!)}. Si sigue disponible, podrás retomarla.',
                  style: _text(14, color: muted),
                ),
                const SizedBox(height: 12),
                _secondaryActionButton(
                  key: const Key('intervention-refresh-postponed'),
                  label: 'Actualizar sugerencia',
                  onPressed: busy || loading ? null : () => _act(() async {}),
                  icon: Icons.refresh,
                ),
              ],
            ),
          ),
        ] else if (accepted) ...[
          if (widget.pauseExecutions != null || _demo)
            _primary(switch (item.recommendedExerciseId) {
              'screenBreak' => 'Realizar pausa sin pantalla',
              'breathing' => 'Realizar pausa de respiración',
              _ => 'Realizar una pausa',
            }, _available ? _openPause : null),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBF2),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFF1E4B7)),
            ),
            child: Text(
              widget.pauseExecutions == null && !_demo
                  ? 'Aceptaste la sugerencia.'
                  : 'Aceptaste la sugerencia. Cuando quieras, puedes hacer esta pausa para desconectarte un momento.',
              textAlign: TextAlign.center,
              style: _text(13, color: muted),
            ),
          ),
        ],
        if (!pending && !failed && !loading) ...[
          const SizedBox(height: 16),
          _feedbackCard(),
        ],
      ],
    );
  }

  Future<void> _repeat() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.repository.updateIntervention(
        item.copyWith(status: EunoraInterventionStatus.accepted),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No pudimos actualizar la sugerencia.')),
        );
      }
    }
  }

  Future<void> _information() async {
    final details = _friendlyInformationItems;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: const Color(0xFFF7FAF9),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '¿Qué es esta sugerencia?',
                style: _text(20, weight: FontWeight.w600, color: ink),
              ),
              const SizedBox(height: 10),
              Text(
                (_demo || item.strategyName == 'user_requested')
                    ? 'Esta sugerencia nació de tu elección. Puedes hacer una pausa o decidir cómo continuar.'
                    : 'Eunora te acompaña con sugerencias breves cuando nota un momento en el que podrías querer hacer una pausa o retomar tu intención.',
                style: _text(14, color: ink),
              ),
              const SizedBox(height: 14),
              Text(
                'Para mostrarla, solo considera información general como:',
                style: _text(14, color: muted),
              ),
              const SizedBox(height: 10),
              for (final value in details)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        margin: const EdgeInsets.only(top: 2),
                        width: 18,
                        height: 18,
                        decoration: const BoxDecoration(
                          color: Color(0xFFE9F6F2),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.check, color: teal, size: 12),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(value, style: _text(14, color: ink)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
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
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.0, 0.55, 0.85, 1.0],
                    colors: [
                      Color(0x1AF7FAF9),
                      Color(0x00F7FAF9),
                      Color(0xD9F7FAF9),
                      Color(0xFFF7FAF9),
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
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 440),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _summary(),
                                  if (!loading &&
                                      !failed &&
                                      item.canRespondAt(DateTime.now()) &&
                                      (!widget.requireCurrentDelivery ||
                                          _deliveryAvailable) &&
                                      widget.repository.contextSupport != null)
                                    ContextSupportCard(
                                      repository:
                                          widget.repository.contextSupport!,
                                      messageOnly: true,
                                      messageBuilder: (_, message) =>
                                          message == null
                                          ? const SizedBox.shrink()
                                          : _section(
                                              'Tu mensaje personal',
                                              Text(message),
                                            ),
                                      trigger: 'intervention',
                                      interventionId: item.id,
                                    ),
                                  const SizedBox(height: 10),

                                  _section(
                                    '¿Por qué apareció?',
                                    Text(
                                      widget.repository.usesServerInterventions
                                          ? _friendlyReason
                                          : item.reason,
                                      style: _text(14, color: muted),
                                    ),
                                    iconAsset:
                                        'assets/icons/features/compass.png',
                                  ),
                                  const SizedBox(height: 10),
                                  if (!widget
                                      .repository
                                      .usesServerInterventions) ...[
                                    _section(
                                      'Tu respuesta',
                                      Text(item.response),
                                    ),
                                    const SizedBox(height: 10),
                                    _section('Resultado', Text(item.result)),
                                  ],
                                  const SizedBox(height: 18),
                                  if (widget.repository.usesServerInterventions)
                                    _serverActions()
                                  else
                                    SizedBox(
                                      height: 48,
                                      child: FilledButton(
                                        key: const ValueKey(
                                          'intervention_repeat',
                                        ),
                                        onPressed: busy ? null : _repeat,
                                        style: FilledButton.styleFrom(
                                          backgroundColor: purple,
                                          shape: const StadiumBorder(),
                                        ),
                                        child: busy
                                            ? const CircularProgressIndicator(
                                                color: Colors.white,
                                              )
                                            : const Text('Repetir actividad'),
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

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(18, 22, 18, 14),
    child: Row(
      children: [
        InkWell(
          key: const ValueKey('intervention_detail_back'),
          onTap: () => Navigator.maybePop(context),
          child: const SizedBox(
            width: 28,
            height: 28,
            child: Icon(Icons.arrow_back, size: 22, color: ink),
          ),
        ),
        const SizedBox(width: 17),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      _demo
                          ? 'Sugerencia de demostración'
                          : 'Sugerencia de Eunora',
                      style: _text(20, weight: FontWeight.w600, color: ink),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('intervention_used_information'),
                    onPressed: _information,
                    tooltip: 'Más información sobre esta sugerencia',
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    icon: const Icon(
                      Icons.help_rounded,
                      color: EunoraTokens.purple600,
                      size: 20,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                'Tú decides cómo continuar.',
                style: _text(14, color: muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  Widget _summary() {
    final occurredAt = item.occurredAt.toLocal();
    final time =
        '${occurredAt.hour.toString().padLeft(2, '0')}:'
        '${occurredAt.minute.toString().padLeft(2, '0')}';
    return Container(
      constraints: const BoxConstraints(minHeight: 96),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F5FF),
        border: Border.all(color: const Color(0xFFC8BFFF)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0xFFEEE9FF),
              shape: BoxShape.circle,
            ),
            child: Image.asset(
              item.iconAsset,
              width: 30,
              height: 30,
              fit: BoxFit.contain,

              errorBuilder: (_, _, _) =>
                  const Icon(Icons.spa_outlined, size: 29, color: purple),
            ),
          ),

          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: _text(16, weight: FontWeight.w600, color: ink),
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 6,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: item.status == EunoraInterventionStatus.completed
                            ? const Color(0xFFDDF4EC)
                            : const Color(0xFFFFF0D4),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(status, style: _text(12, color: teal)),
                    ),
                    if (item.durationMinutes > 0)
                      Text(
                        '· ${item.durationMinutes} min',
                        style: _text(12, color: muted),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${occurredAt.day}/${occurredAt.month} · $time',
                  style: _text(12, color: muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(String title, Widget child, {String? iconAsset}) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: const Color(0xFFE4E9F0)),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (iconAsset != null) ...[
              Image.asset(
                iconAsset,
                width: 20,
                height: 20,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.explore_outlined, size: 20, color: teal),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                title,
                style: _text(16, weight: FontWeight.w600, color: ink),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}
