import '../../../core/api/api_pause_executions.dart';

import 'package:flutter/material.dart';

import '../../../shared/widgets/eunora_bottom_nav.dart';
import 'analytics_intervention_detail_page.dart';
import '../domain/messages_interventions.dart';
import '../domain/pause_history.dart';
import '../../pause/data/pause_catalog_data.dart';
import '../../pause/models/pause_models.dart';
import '../../../core/theme/eunora_tokens.dart';

/// ANA05 · Historial de pausas e intervenciones.
class EunoraAnalyticsInterventionsPage extends StatefulWidget {
  const EunoraAnalyticsInterventionsPage({
    super.key,
    this.pauseExecutions,
    this.initialFilter = 0,
    required this.repository,
    required this.onTabSelected,
  }) : assert(initialFilter >= 0 && initialFilter <= 2);
  final int initialFilter;
  final MessagesInterventionsRepository repository;
  final ApiPauseExecutions? pauseExecutions;
  final ValueChanged<int> onTabSelected;
  @override
  State<EunoraAnalyticsInterventionsPage> createState() =>
      _EunoraAnalyticsInterventionsPageState();
}

class _EunoraAnalyticsInterventionsPageState
    extends State<EunoraAnalyticsInterventionsPage> {
  static const ink = Color(0xFF102A31),
      muted = Color(0xFF5F708F),
      purple = Color(0xFF8B7ED8),
      border = Color(0xFFE4E9F0);

  TextStyle _text(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = ink,
  }) {
    final double fontSize;

    if (size >= 18) {
      fontSize = 20;
    } else if (size >= 14) {
      fontSize = 16;
    } else if (size >= 11) {
      fontSize = 14;
    } else if (size >= 10) {
      fontSize = 13;
    } else {
      fontSize = 12;
    }

    return TextStyle(
      fontFamily: 'Inter',
      fontSize: fontSize,
      fontWeight: weight,
      color: color,
      height: 1.3,
    );
  }

  PauseHistory history = PauseHistory([], []);
  int _request = 0;
  static const teal = Color(0xFF176B66);
  late int filter;
  bool loading = true, failed = false;
  bool _checkingAvailable = false;
  @override
  void initState() {
    super.initState();
    filter = widget.initialFilter;
    widget.repository.addListener(_reload);
    _load();
  }

  @override
  void didUpdateWidget(covariant EunoraAnalyticsInterventionsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      oldWidget.repository.removeListener(_reload);
      widget.repository.addListener(_reload);
    }
    if (oldWidget.repository != widget.repository ||
        oldWidget.pauseExecutions != widget.pauseExecutions) {
      history = PauseHistory([], []);
      loading = true;
      failed = false;
      _load();
    }
  }

  @override
  void dispose() {
    widget.repository.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final api = widget.pauseExecutions;
      final profile = await api?.api.sessions.localProfileId();
      final suggestions = await widget.repository.loadInterventions();
      final pauses = await api?.fullHistory() ?? [];
      if (api != null && await api.api.sessions.localProfileId() != profile) {
        throw StateError('El perfil cambió.');
      }
      if (!mounted || request != _request) return;
      setState(() {
        history = PauseHistory(suggestions, pauses);
        loading = false;
        failed = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        loading = false;
        failed = true;
      });
    }
  }

  List<PauseHistoryEntry> get visible => history.filtered(filter);

  PauseSpec? _spec(PauseHistoryEntry entry) {
    for (final spec in pauseSpecs) {
      if (spec.kind.name == entry.pause?['exercise_id']) return spec;
    }
    return null;
  }

  String _title(PauseHistoryEntry entry) => entry.isPause
      ? _spec(entry)?.title ?? 'Pausa consciente'
      : entry.suggestion!.title;

  String _date(PauseHistoryEntry entry) {
    final local = entry.occurredAt.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${_dayLabel(local)} · $hour:$minute';
  }

  Future<void> _openEntry(PauseHistoryEntry entry) async {
    if (!entry.isPause) {
      await _detail(entry.suggestion!);
      return;
    }
    final pause = entry.pause!;
    final seconds = pause['effective_seconds'] as int?;
    final spec = _spec(entry);
    final tone = spec?.color ?? teal;
    final completed = pause['status'] == 'completed';
    final openSuggestion = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: const Color(0xFFF7FAF9),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            key: const ValueKey('pause_history_detail'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 56,
                  height: 56,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: spec?.softColor ?? EunoraTokens.teal100,
                    shape: BoxShape.circle,
                  ),
                  child: Image.asset(
                    spec?.iconAsset ?? 'assets/icons/decorative/lotus.png',
                    color: tone,
                    colorBlendMode: BlendMode.srcIn,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _title(entry),
                textAlign: TextAlign.center,
                style: _text(20, weight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 6,
                runSpacing: 6,
                children: [
                  _chip(
                    entry.status,
                    completed ? teal : const Color(0xFF574B96),
                  ),
                  _chip(entry.origin, const Color(0xFF574B96)),
                ],
              ),
              const SizedBox(height: 16),
              _detailSurface([
                _detailRow(
                  'assets/icons/navigation/calendar.png',
                  'Fecha',
                  _date(entry),
                ),
                const Divider(height: 20, color: border),
                _detailRow(
                  'assets/icons/features/clock.png',
                  'Duración',
                  seconds == null
                      ? 'No disponible'
                      : '${seconds ~/ 60} min ${seconds % 60} s',
                ),
              ]),
              const SizedBox(height: 10),
              _detailSurface([
                Text(
                  '¿Te resultó útil?',
                  textAlign: TextAlign.center,
                  style: _text(13, weight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: switch (entry.helpfulnessLabel) {
                        'Sí' => EunoraTokens.teal100,
                        'Más o menos' => const Color(0xFFFFF0D4),
                        'No' => EunoraTokens.pink100,
                        _ => EunoraTokens.neutral100,
                      },
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      entry.helpfulnessLabel,
                      key: const ValueKey('pause_history_helpfulness'),
                      textAlign: TextAlign.center,
                      style: _text(12, weight: FontWeight.w600),
                    ),
                  ),
                ),
              ]),
              if (entry.suggestion != null) ...[
                const SizedBox(height: 10),
                _detailSurface([
                  _detailRow(
                    'assets/icons/features/intervention.png',
                    'Respuesta a la sugerencia',
                    entry.suggestion!.status.label,
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(sheetContext, true),
                    child: const Text('Ver sugerencia original'),
                  ),
                ]),
              ],
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: teal,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(sheetContext, false),
                child: const Text('Cerrar'),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && openSuggestion == true && entry.suggestion != null) {
      await _detail(entry.suggestion!);
    }
  }

  Widget _detailSurface(List<Widget> children) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  Widget _detailRow(String asset, String label, String value) => Row(
    children: [
      Container(
        width: 34,
        height: 34,
        padding: const EdgeInsets.all(8),
        decoration: const BoxDecoration(
          color: EunoraTokens.teal100,
          shape: BoxShape.circle,
        ),
        child: Image.asset(asset, color: teal, colorBlendMode: BlendMode.srcIn),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: _text(9, color: muted)),
            Text(value, style: _text(12, weight: FontWeight.w600)),
          ],
        ),
      ),
    ],
  );

  Future<void> _openAvailable() async {
    if (_checkingAvailable) return;
    final repository = widget.repository;
    setState(() => _checkingAvailable = true);
    try {
      final candidates = await repository.loadDeliverableInterventions();
      if (!mounted || !identical(repository, widget.repository)) return;
      final selected = await showModalBottomSheet<EunoraIntervention>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: const Color(0xFFF7FAF9),
        constraints: const BoxConstraints(maxWidth: 440),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        builder: (sheetContext) => _availableSheet(sheetContext, candidates),
      );
      if (!mounted ||
          !identical(repository, widget.repository) ||
          selected == null) {
        return;
      }
      final fresh = await repository.loadDeliverableIntervention(selected.id);
      if (!mounted || !identical(repository, widget.repository)) return;
      if (fresh == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('La sugerencia ya no está disponible.')),
        );
        return;
      }
      await _detail(fresh, requireCurrentDelivery: true);
    } catch (_) {
      if (mounted && identical(repository, widget.repository)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No pudimos consultar las sugerencias. Inténtalo nuevamente.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _checkingAvailable = false);
    }
  }

  Widget _availableIcon(String asset, {double size = 44}) => Container(
    width: size,
    height: size,
    padding: EdgeInsets.all(size * .22),
    decoration: const BoxDecoration(
      color: EunoraTokens.purple100,
      shape: BoxShape.circle,
    ),
    child: Image.asset(
      asset,
      color: EunoraTokens.purple700,
      colorBlendMode: BlendMode.srcIn,
    ),
  );

  Widget _availableSheet(
    BuildContext sheetContext,
    List<EunoraIntervention> candidates,
  ) => SafeArea(
    top: false,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(sheetContext).height * .76,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        child: Column(
          key: const ValueKey('available_interventions_sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: _availableIcon(
                'assets/icons/features/intervention.png',
                size: 48,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Sugerencias disponibles',
              textAlign: TextAlign.center,
              style: _text(18, weight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              candidates.isEmpty
                  ? 'Cuando tengas una sugerencia vigente, podrás verla aquí.'
                  : 'Elige una sugerencia para revisarla y decidir cómo continuar.',
              textAlign: TextAlign.center,
              style: _text(11, color: muted),
            ),
            const SizedBox(height: 16),
            Flexible(
              child: candidates.isEmpty
                  ? SingleChildScrollView(
                      child: _detailSurface([
                        Center(
                          child: Image.asset(
                            'assets/icons/decorative/lotus.png',
                            width: 36,
                            height: 36,
                            color: EunoraTokens.teal700,
                            colorBlendMode: BlendMode.srcIn,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'No tienes sugerencias disponibles ahora.',
                          textAlign: TextAlign.center,
                          style: _text(13, weight: FontWeight.w600),
                        ),
                      ]),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: candidates.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, index) {
                        final item = candidates[index];
                        return _availableCard(
                          item,
                          () => Navigator.pop(sheetContext, item),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              key: const ValueKey('available_interventions_close'),
              style: FilledButton.styleFrom(
                backgroundColor: teal,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: () => Navigator.pop(sheetContext),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _availableCard(EunoraIntervention item, VoidCallback onTap) {
    final entry = PauseHistoryEntry(suggestion: item);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: EunoraTokens.purple200),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('available_intervention_${item.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              _availableIcon(item.iconAsset),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, style: _text(13, weight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      children: [
                        _chip(entry.origin, EunoraTokens.purple700),
                        _chip(item.status.label, teal),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(_date(entry), style: _text(9, color: muted)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              RotatedBox(
                quarterTurns: 2,
                child: Image.asset(
                  'assets/icons/actions/back.png',
                  width: 20,
                  height: 20,
                  color: EunoraTokens.purple700,
                  colorBlendMode: BlendMode.srcIn,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _availableButton() => Padding(
    padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
    child: OutlinedButton.icon(
      key: const Key('interventions_available'),
      onPressed: _checkingAvailable ? null : _openAvailable,
      style: OutlinedButton.styleFrom(
        foregroundColor: EunoraTokens.purple700,
        side: const BorderSide(color: EunoraTokens.purple400),
        minimumSize: const Size.fromHeight(48),
        shape: const StadiumBorder(),
      ),
      icon: Image.asset(
        'assets/icons/features/intervention.png',
        width: 20,
        height: 20,
        color: _checkingAvailable ? muted : EunoraTokens.purple700,
        colorBlendMode: BlendMode.srcIn,
      ),
      label: Text(
        _checkingAvailable ? 'Consultando…' : 'Ver sugerencias disponibles',
      ),
    ),
  );

  Future<void> _detail(
    EunoraIntervention item, {
    bool requireCurrentDelivery = false,
  }) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => EunoraAnalyticsInterventionDetailPage(
          intervention: item,
          requireCurrentDelivery: requireCurrentDelivery,
          repository: widget.repository,
          pauseExecutions: widget.pauseExecutions,
          onTabSelected: widget.onTabSelected,
        ),
      ),
    );
    if (mounted) await _load();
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
                      if (widget.repository.usesServerInterventions)
                        _availableButton(),
                      Expanded(
                        child: loading
                            ? const Center(child: CircularProgressIndicator())
                            : failed
                            ? _empty(
                                'No pudimos cargar tus pausas e intervenciones.',
                                _load,
                              )
                            : RefreshIndicator(
                                color: EunoraTokens.brandTeal,
                                onRefresh: _load,
                                semanticsLabel: 'Actualizar',
                                child: SingleChildScrollView(
                                  physics: const AlwaysScrollableScrollPhysics(
                                    parent: ClampingScrollPhysics(),
                                  ),
                                  key: const ValueKey('interventions_scroll'),
                                  padding: const EdgeInsets.fromLTRB(
                                    18,
                                    0,
                                    18,
                                    18,
                                  ),
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 440,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          _summary(),
                                          const SizedBox(height: 16),
                                          _filters(),
                                          const SizedBox(height: 12),
                                          if (visible.isEmpty)
                                            _empty(
                                              filter == 1
                                                  ? 'Aún no tienes pausas registradas.'
                                                  : filter == 2
                                                  ? 'Aún no tienes sugerencias registradas.'
                                                  : 'Aún no tienes pausas ni sugerencias registradas.',
                                            )
                                          else
                                            for (final intervention
                                                in visible) ...[
                                              _card(intervention),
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

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(18, 22, 18, 14),
    child: Row(
      children: [
        InkWell(
          key: const ValueKey('interventions_back'),
          onTap: () => Navigator.maybePop(context),
          child: SizedBox(
            width: 28,
            height: 28,
            child: Image.asset(
              'assets/icons/actions/back.png',
              color: teal,
              colorBlendMode: BlendMode.srcIn,
            ),
          ),
        ),
        const SizedBox(width: 17),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pausas e intervenciones',
                style: _text(20, weight: FontWeight.w600),
              ),
              Text(
                'Revisa tus sugerencias y las pausas que realizaste.',
                style: _text(12, color: muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _summary() {
    final now = DateTime.now();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FBF8),
        border: Border.all(color: EunoraTokens.teal300),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text('Esta semana', style: _text(10, color: muted)),
          const SizedBox(height: 8),
          IntrinsicHeight(
            child: Row(
              children: [
                _counter(
                  'Intervenciones',
                  (history.suggested(now) + history.requested(now)).toString(),
                  'assets/icons/decorative/lotus.png',
                  purple,
                  'suggested',
                ),
                const VerticalDivider(width: 1),
                _counter(
                  'Intervenciones aceptadas',
                  (history.accepted(now) + history.requestedAccepted(now))
                      .toString(),
                  'assets/icons/features/intervention.png',
                  teal,
                  'accepted',
                ),
                const VerticalDivider(width: 1),
                _counter(
                  'Completadas',
                  widget.pauseExecutions == null
                      ? '—'
                      : history.completed(now).toString(),
                  'assets/icons/actions/check.png',
                  teal,
                  'completed',
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Voluntarias: ${history.requested(now)} · '
            'Aceptadas: ${history.requestedAccepted(now)}',
            key: const ValueKey('history_requested_counts'),
            textAlign: TextAlign.center,
            style: _text(10, color: muted),
          ),
        ],
      ),
    );
  }

  Widget _counter(
    String label,
    String value,
    String asset,
    Color color,
    String key,
  ) => Expanded(
    child: Column(
      children: [
        Container(
          width: 36,
          height: 36,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .12),
            shape: BoxShape.circle,
          ),
          child: Image.asset(
            asset,
            color: color,
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          key: ValueKey('history_count_$key'),
          style: _text(20, weight: FontWeight.w700),
        ),
        Text(label, textAlign: TextAlign.center, style: _text(9)),
      ],
    ),
  );

  Widget _filters() {
    const labels = ['Todas', 'Pausas', 'Sugerencias'];
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Semantics(
              selected: filter == i,
              button: true,
              child: Material(
                color: filter == i ? teal : Colors.white,
                shape: RoundedRectangleBorder(
                  side: BorderSide(color: filter == i ? teal : border),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: InkWell(
                  key: ValueKey('interventions_filter_$i'),
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => setState(() => filter = i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 2,
                    ),
                    child: Text(
                      labels[i],
                      textAlign: TextAlign.center,
                      style: _text(
                        9,
                        weight: FontWeight.w500,
                        color: filter == i ? Colors.white : muted,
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

  String _dayLabel(DateTime value) {
    final local = value.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = DateTime(today.year, today.month, today.day - 1);

    if (day.isAtSameMomentAs(today)) return 'Hoy';
    if (day.isAtSameMomentAs(yesterday)) return 'Ayer';

    return '${day.day.toString().padLeft(2, '0')}/'
        '${day.month.toString().padLeft(2, '0')}/'
        '${day.year}';
  }

  Widget _card(PauseHistoryEntry entry) {
    final spec = _spec(entry);
    final completed = entry.pause?['status'] == 'completed';
    final tone = spec?.color ?? purple;
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey(
          entry.isPause
              ? 'pause_card_${entry.id}'
              : 'intervention_card_${entry.id}',
        ),
        onTap: () => _openEntry(entry),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: spec?.softColor ?? const Color(0xFFEEE9FF),
                  shape: BoxShape.circle,
                ),
                child: Image.asset(
                  spec?.iconAsset ??
                      entry.suggestion?.iconAsset ??
                      'assets/icons/decorative/lotus.png',
                  color: tone,
                  colorBlendMode: BlendMode.srcIn,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _title(entry),
                      style: _text(13, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      children: [
                        _chip(
                          entry.status,
                          completed ? teal : const Color(0xFF574B96),
                        ),
                        _chip(entry.origin, const Color(0xFF574B96)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(_date(entry), style: _text(9, color: muted)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, size: 22, color: teal),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(label, style: _text(9, color: color)),
  );

  Widget _empty(String t, [VoidCallback? retry]) => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(
      children: [
        Text(
          t,
          textAlign: TextAlign.center,
          style: _text(12, color: muted),
        ),
        if (retry != null)
          TextButton(onPressed: retry, child: const Text('Reintentar')),
      ],
    ),
  );
}
