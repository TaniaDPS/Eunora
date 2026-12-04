import 'package:flutter/material.dart';

import '../domain/context_support.dart';

class ContextSupportCard extends StatefulWidget {
  const ContextSupportCard({
    super.key,
    required this.repository,
    required this.trigger,
    this.interventionId,
    this.messageOnly = false,
    this.messageBuilder,
  });
  final ContextSupportRepository repository;
  final String trigger;
  final String? interventionId;
  final bool messageOnly;

  /// Allows a screen to embed the selected message in its own layout.
  final Widget Function(BuildContext context, String? message)? messageBuilder;

  @override
  State<ContextSupportCard> createState() => _ContextSupportCardState();
}

class _ContextSupportCardState extends State<ContextSupportCard>
    with WidgetsBindingObserver {
  ContextSupportData? data;
  bool failed = false;
  int generation = 0;
  bool visible = true;

  @override
  void initState() {
    super.initState();
    visible =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    widget.repository.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(covariant ContextSupportCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      oldWidget.repository.removeListener(_load);
      widget.repository.addListener(_load);
    }
    if (oldWidget.repository != widget.repository ||
        oldWidget.trigger != widget.trigger ||
        oldWidget.interventionId != widget.interventionId) {
      _load();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    generation++;
    visible = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      _load();
    } else {
      setState(() => data = null);
    }
  }

  Future<void> _load() async {
    if (!visible || !mounted) return;
    final request = ++generation;
    setState(() {
      data = null;
      failed = false;
    });
    try {
      final result = await widget.repository.load(
        trigger: widget.trigger,
        interventionId: widget.interventionId,
      );
      if (mounted && request == generation) setState(() => data = result);
    } catch (_) {
      if (mounted && request == generation) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    generation++;
    widget.repository.removeListener(_load);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = data;
    final messageBuilder = widget.messageBuilder;
    if (messageBuilder != null) {
      return messageBuilder(context, failed ? null : value?.message);
    }
    if (failed) {
      return TextButton(
        onPressed: _load,
        child: const Text('Actualizar apoyo contextual'),
      );
    }
    if (value == null || (widget.messageOnly && value.message == null)) {
      return const SizedBox.shrink();
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (value.message != null) ...[
              const Text(
                'Tu mensaje personal',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(value.message!),
            ],
            if (!widget.messageOnly) ...[
              const SizedBox(height: 8),
              const Text(
                'Sugerencia por reglas',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              if (value.breakMinutes != null)
                Text('Pausa opcional: ${value.breakMinutes} min'),
              Text(value.reason),
              Text(
                'Fuente: ${switch (value.source) {
                  'focus_events' => 'sesiones de enfoque',
                  'usage_metric' => 'ventana de uso observada',
                  _ => 'sin registros suficientes',
                }} · registros: ${value.sampleSize}',
              ),
            ],
          ],
        ),
      ),
    );
  }
}
