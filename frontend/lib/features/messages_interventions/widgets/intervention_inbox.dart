import '../../../core/api/api_pause_executions.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/usage/usage_metric_uploader.dart';
import '../domain/messages_interventions.dart';
import '../pages/analytics_intervention_detail_page.dart';

/// In-app delivery only: server permission/quiet hours and due dates remain authoritative.
class InterventionInbox extends StatefulWidget {
  const InterventionInbox({
    super.key,
    this.pauseExecutions,
    required this.repository,
    this.uploader,
    required this.onTabSelected,
  });
  final MessagesInterventionsRepository repository;
  final ApiPauseExecutions? pauseExecutions;
  final UsageMetricUploader? uploader;
  final ValueChanged<int> onTabSelected;
  @override
  State<InterventionInbox> createState() => _InterventionInboxState();
}

class _InterventionInboxState extends State<InterventionInbox>
    with WidgetsBindingObserver {
  EunoraIntervention? item;
  Timer? timer;
  int revision = 0;
  Object? confirmed;
  bool visible = true;
  bool failed = false;
  bool opening = false;
  @override
  void initState() {
    super.initState();
    visible =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    widget.repository.addListener(_load);
    widget.uploader?.addListener(_uploaded);
    timer = Timer.periodic(const Duration(minutes: 1), (_) => _load());
    _load();
  }

  void _uploaded() {
    final value = widget.uploader?.snapshot['confirmed'];
    if (value == confirmed) return;
    confirmed = value;
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    visible = state == AppLifecycleState.resumed;
    revision++;
    if (visible) {
      _load();
    } else {
      setState(() => item = null);
    }
  }

  Future<void> _load() async {
    if (!visible || !mounted) return;
    final request = ++revision;
    try {
      final rows = await widget.repository.loadDeliverableInterventions();
      if (mounted && request == revision) {
        setState(() {
          item = rows.firstOrNull;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted && request == revision) {
        setState(() {
          item = null;
          failed = true;
        });
      }
    }
  }

  Future<void> _open() async {
    final selected = item;
    if (selected == null || opening) return;
    opening = true;
    try {
      final allowed = await widget.repository.loadDeliverableInterventions();
      if (!mounted || !visible) return;
      if (!allowed.any((candidate) => candidate.id == selected.id)) {
        await _load();
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => EunoraAnalyticsInterventionDetailPage(
            intervention: selected,
            repository: widget.repository,
            pauseExecutions: widget.pauseExecutions,
            onTabSelected: widget.onTabSelected,
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          item = null;
          failed = true;
        });
      }
    } finally {
      opening = false;
      if (mounted) await _load();
    }
  }

  @override
  void dispose() {
    revision++;
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.repository.removeListener(_load);
    widget.uploader?.removeListener(_uploaded);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!visible || (item == null && !failed)) return const SizedBox.shrink();
    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(12),
      color: const Color(0xFFF7F5FF),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                item?.title ?? 'No pudimos actualizar las sugerencias.',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            TextButton(
              key: const Key('intervention-inbox-open'),
              onPressed: failed ? _load : _open,
              child: Text(failed ? 'Reintentar' : 'Ver sugerencia'),
            ),
          ],
        ),
      ),
    );
  }
}
