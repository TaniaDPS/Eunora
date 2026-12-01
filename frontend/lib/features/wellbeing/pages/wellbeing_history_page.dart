import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../data/mood_energy_store.dart';

class WellbeingHistoryPage extends StatefulWidget {
  const WellbeingHistoryPage({super.key, required this.store});
  final MoodEnergyStore store;

  @override
  State<WellbeingHistoryPage> createState() => _WellbeingHistoryPageState();
}

class _WellbeingHistoryPageState extends State<WellbeingHistoryPage> {
  bool _busy = false;
  bool _notes = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _run(widget.store.load);
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) setState(() => _message = widget.store.syncMessage);
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = 'No pudimos completar la operación. Tus registros locales se conservan.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export({required bool remote}) => _run(() async {
    if (remote) await widget.store.refreshHistory();
    final data = await widget.store.exportJson(includeNotes: _notes);
    if (!mounted) return;
    setState(() => _busy = false);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          remote ? 'Bienestar local y remoto' : 'Bienestar de este dispositivo',
        ),
        content: SingleChildScrollView(child: SelectableText(data)),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: data));
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            },
            child: const Text('Copiar JSON'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  });

  Future<void> _delete(MoodEnergyEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Eliminar este registro?'),
        content: const Text(
          'Se elimina también la nota local. Si se compartió, solicitaremos su borrado remoto. Sin conexión, el borrado quedará pendiente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _run(() => widget.store.remove(entry.id!));
  }

  Widget _card(Widget child) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: EunoraTokens.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: EunoraTokens.border),
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );

  Widget _entry(MoodEnergyEntry entry) {
    final date = entry.recordedAt.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    final status = entry.pending
        ? 'Envío pendiente'
        : entry.synced
        ? 'Compartido'
        : entry.remotePossible
        ? 'Sin envío confirmado; consulta servidor'
        : 'Solo dispositivo';
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: EunoraTokens.pink100,
                child: Image.asset(
                  'assets/icons/emotions/${switch (entry.mood) {
                    1 => 'bad',
                    2 => 'tense',
                    3 => 'neutral',
                    4 => 'good',
                    _ => 'happy',
                  }}.png',
                  width: 28,
                  height: 28,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  MoodEnergyStore.moodLabel(entry.mood),
                  style: EunoraTypography.sectionTitleStyle,
                ),
              ),
              IconButton(
                tooltip: 'Eliminar registro',
                icon: const Icon(Icons.delete_outline),
                onPressed: _busy || entry.id == null
                    ? null
                    : () => _delete(entry),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Ánimo ${entry.mood}/5 · Energía ${entry.energy}/5',
            style: EunoraTypography.bodyStyle,
          ),
          const SizedBox(height: 6),
          Text(
            '${two(date.day)}/${two(date.month)}/${date.year} · ${two(date.hour)}:${two(date.minute)}',
            style: EunoraTypography.secondaryStyle,
          ),
          Text(entry.timeZone, style: EunoraTypography.captionStyle),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: entry.pending || entry.remotePossible && !entry.synced
                  ? EunoraTokens.amber100
                  : EunoraTokens.teal50,
              borderRadius: BorderRadius.circular(EunoraTokens.radiusPill),
            ),
            child: Text(status, style: EunoraTypography.captionStyle),
          ),
          if (entry.note != null) ...[
            const SizedBox(height: 12),
            const Text(
              'Tu nota · solo en este dispositivo',
              style: EunoraTypography.captionStyle,
            ),
            const SizedBox(height: 4),
            Text(entry.note!, style: EunoraTypography.bodyStyle),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.store.entries.reversed.toList();
    return Scaffold(
      backgroundColor: EunoraTokens.background,
      body: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.20,
                child: Image.asset(
                  'assets/images/backgrounds/02_botanical_background_analytic.png',
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                ),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        BackButton(
                          color: EunoraTokens.ink,
                          onPressed: _busy
                              ? null
                              : () => Navigator.maybePop(context),
                        ),
                        const Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: Text(
                              'Registros de bienestar',
                              style: EunoraTypography.pageTitleStyle,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Ánimo y energía declarados por ti. Las notas permanecen en este dispositivo.',
                      style: EunoraTypography.secondaryStyle,
                    ),
                    const SizedBox(height: 16),
                    if (_message != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(_message!),
                      ),
                    if (_busy) const LinearProgressIndicator(),
                    if (entries.isEmpty)
                      _card(const Text('Aún no hay registros.')),
                    for (final entry in entries) _entry(entry),
                    _card(
                      ExpansionTile(
                        key: const ValueKey('wellbeing_data_options'),
                        tilePadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.tune,
                          color: EunoraTokens.brandTeal,
                        ),
                        title: const Text(
                          'Opciones de datos',
                          style: EunoraTypography.cardTitleStyle,
                        ),
                        children: [
                          if (widget.store.api != null)
                            Wrap(
                              spacing: 8,
                              children: [
                                TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _run(widget.store.retrySync),
                                  child: const Text(
                                    'Reintentar envíos y borrados',
                                  ),
                                ),
                                TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _run(widget.store.refreshHistory),
                                  child: const Text('Consultar servidor'),
                                ),
                              ],
                            ),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _notes,
                            onChanged: _busy
                                ? null
                                : (value) =>
                                      setState(() => _notes = value ?? false),
                            title: const Text(
                              'Incluir notas locales en la exportación',
                            ),
                            subtitle: const Text(
                              'Solo se incluyen en el JSON que tú copies. No se envían a la API.',
                            ),
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _export(remote: false),
                                child: const Text('Exportar dispositivo'),
                              ),
                              if (widget.store.api != null)
                                TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _export(remote: true),
                                  child: const Text(
                                    'Exportar local y servidor',
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
