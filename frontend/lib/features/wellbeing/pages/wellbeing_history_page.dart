import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../data/mood_energy_store.dart';
import '../widgets/wellbeing_entry_card.dart';

class WellbeingHistoryPage extends StatefulWidget {
  const WellbeingHistoryPage({super.key, required this.store});
  final MoodEnergyStore store;

  @override
  State<WellbeingHistoryPage> createState() => _WellbeingHistoryPageState();
}

class _WellbeingHistoryPageState extends State<WellbeingHistoryPage> {
  bool _busy = false;
  bool _loaded = false;
  bool _syncError = false;
  String? _actionError;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _syncError = false;
      _actionError = null;
    });
    try {
      // Show local records without waiting for the network.
      await widget.store.load();
      if (!mounted) return;
      setState(() => _loaded = true);
      if (widget.store.api != null) {
        var syncError = false;
        if (widget.store.hasPendingSync) {
          await widget.store.retrySync();
          syncError = widget.store.hasSyncError;
        }
        await widget.store.refreshHistory();
        if (mounted) {
          setState(() => _syncError = syncError);
        }
      }
    } catch (_) {
      if (mounted) setState(() => _syncError = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(MoodEnergyEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Eliminar este registro?'),
        content: Text(
          'Se eliminará el registro del ${_dateLabel(entry)} y su nota. '
          'Si lo compartiste, también se solicitará su eliminación del servidor. '
          'Esta acción no se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: EunoraTokens.coral600,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy) return;
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await widget.store.remove(entry.id!);
      if (mounted) {
        setState(() {
          _syncError = _syncError || widget.store.hasSyncError;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _actionError = 'No pudimos eliminar este registro.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _dateLabel(MoodEnergyEntry entry) {
    final date = widget.store.localTime(entry.recordedAt);
    final now = widget.store.calendarNow;
    final day = DateTime(date.year, date.month, date.day);
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    String two(int value) => value.toString().padLeft(2, '0');
    final label = day == today
        ? 'Hoy'
        : day == yesterday
        ? 'Ayer'
        : '${two(date.day)}/${two(date.month)}/${date.year}';
    return '$label · ${two(date.hour)}:${two(date.minute)}';
  }

  Widget _card(Widget child) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(EunoraTokens.space3),
    decoration: BoxDecoration(
      color: EunoraTokens.purple50,
      borderRadius: BorderRadius.circular(EunoraTokens.radiusLg),
      border: Border.all(color: EunoraTokens.purple200),
    ),
    child: child,
  );

  Widget _entry(MoodEnergyEntry entry) => Padding(
    padding: const EdgeInsets.only(bottom: EunoraTokens.space3),
    child: WellbeingEntryCard(
      entry: entry,
      dateLabel: _dateLabel(entry),
      showDelete: true,
      onDelete: _busy || entry.id == null ? null : () => _delete(entry),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final entries = _loaded
        ? widget.store.entries.toList()
        : <MoodEnergyEntry>[];
    entries.sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    return Scaffold(
      backgroundColor: const Color(0xFFF7FAF9),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.85,
                child: Image.asset(
                  'assets/images/backgrounds/07_botanical_background.png',
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
                  children: [
                    Stack(
                      alignment: Alignment.topCenter,
                      children: [
                        const Align(
                          alignment: Alignment.topLeft,
                          child: BackButton(color: EunoraTokens.ink),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(40, 8, 40, 0),
                          child: Column(
                            children: [
                              Text(
                                'Historial de bienestar',
                                textAlign: TextAlign.center,
                                style: EunoraTypography.pageTitleStyle.copyWith(
                                  color: EunoraTokens.ink,
                                ),
                              ),
                              Text(
                                'Tus registros de ánimo y energía',
                                textAlign: TextAlign.center,
                                style: EunoraTypography.secondaryStyle.copyWith(
                                  color: EunoraTokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (_busy) const LinearProgressIndicator(),
                    if (_syncError)
                      _card(
                        Column(
                          children: [
                            Text(
                              _loaded
                                  ? 'No pudimos actualizar el historial. Tus registros locales siguen disponibles.'
                                  : 'No pudimos cargar tus registros.',
                              style: EunoraTypography.secondaryStyle,
                              textAlign: TextAlign.center,
                            ),
                            TextButton(
                              onPressed: _busy ? null : _refresh,
                              child: const Text('Reintentar'),
                            ),
                          ],
                        ),
                      ),
                    if (_actionError != null)
                      _card(
                        Text(
                          _actionError!,
                          style: EunoraTypography.secondaryStyle,
                        ),
                      ),
                    if (_loaded && entries.isEmpty && !_busy && !_syncError)
                      _card(const Text('Aún no hay registros.')),
                    for (final entry in entries) _entry(entry),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.info_outline,
                          color: EunoraTokens.textSecondary,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Descarga tus datos desde Perfil > Datos y privacidad.',
                            textAlign: TextAlign.center,
                            style: EunoraTypography.captionStyle.copyWith(
                              color: EunoraTokens.textSecondary,
                            ),
                          ),
                        ),
                      ],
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
