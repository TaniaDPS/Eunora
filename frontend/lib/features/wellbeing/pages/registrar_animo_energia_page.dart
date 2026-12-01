import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../data/mood_energy_store.dart';

/// Registro breve de ánimo y energía, accesible desde el indicador de Inicio.
/// El diseño adapta las tarjetas al ancho disponible y no necesita assets nuevos.
class EunoraRegistrarAnimoEnergiaPage extends StatefulWidget {
  const EunoraRegistrarAnimoEnergiaPage({
    super.key,
    required this.store,
    required this.onTabSelected,
  });

  final MoodEnergyStore store;
  final ValueChanged<int> onTabSelected;

  @override
  State<EunoraRegistrarAnimoEnergiaPage> createState() =>
      _EunoraRegistrarAnimoEnergiaPageState();
}

class _EunoraRegistrarAnimoEnergiaPageState
    extends State<EunoraRegistrarAnimoEnergiaPage> {
  static const _ink = Color(0xFF102A31);
  static const _muted = Color(0xFF667980);
  static const _teal = Color(0xFF176B66);
  static const _pink = Color(0xFFB6538F);
  static const _purple = Color(0xFF7165BE);
  static const _background = Color(0xFFF7FAF9);

  static const _moodLabels = ['Muy mal', 'Mal', 'Regular', 'Bien', 'Muy bien'];
  static const _energyLabels = [
    'Muy baja',
    'Baja',
    'Media',
    'Alta',
    'Muy alta',
  ];

  static const _moodIcons = [
    'assets/icons/emotions/bad.png',
    'assets/icons/emotions/tense.png',
    'assets/icons/emotions/neutral.png',
    'assets/icons/emotions/good.png',
    'assets/icons/emotions/happy.png',
  ];

  final TextEditingController _note = TextEditingController();
  int? _mood;
  int? _energy;
  bool _saving = false;
  bool _share = false;
  String? _noticeVersion;
  bool _loaded = false;

  Future<void> _load() async {
    try {
      await widget.store.load();
      if (!mounted) return;
      setState(() => _loaded = true);
      final notice = await widget.store.sharingNotice();
      if (mounted) {
        setState(
          () => _noticeVersion = notice?['required_notice_version'] as String?,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loaded = true;
        });
      }
    }
  }

  String? _error;

  void _sharingInfo() => showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Tu historial de bienestar'),
      content: Text(
        'Si lo eliges, se guardan ánimo y energía (1–5), fecha y zona para consultar tu historial. Las notas permanecen en este dispositivo y no se usan para entrenamiento. Puedes revocar el consentimiento en Privacidad. La retención remota es de 90 días.${_noticeVersion == null ? '' : ' Aviso $_noticeVersion.'}',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Entendido'),
        ),
      ],
    ),
  );

  @override
  void initState() {
    super.initState();
    _loaded = !widget.store.persistent;
    _load();
    final last = widget.store.latest;
    final now = DateTime.now();
    if (last != null &&
        last.recordedAt.year == now.year &&
        last.recordedAt.month == now.month &&
        last.recordedAt.day == now.day) {
      _mood = last.mood;
      _energy = last.energy;
      _note.text = last.note ?? '';
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || _mood == null || _energy == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.store.save(
        mood: _mood!,
        energy: _energy!,
        note: _note.text,
        share: _share,
        noticeVersion: _noticeVersion,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(widget.store.syncMessage ?? 'Registro guardado.'),
          ),
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'No pudimos guardar tu registro. Inténtalo nuevamente.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color.fromARGB(246, 247, 250, 249),
    body: Stack(
      fit: StackFit.expand,
      children: [
        // Fondo que cubre toda la pantalla, incluida la barra de estado.
        Positioned.fill(
          child: IgnorePointer(
            child: Opacity(
              opacity: 0.10,
              child: Image.asset(
                'assets/images/backgrounds/07_botanical_background.png',
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),

        // El contenido permanece dentro del área segura.
        SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _header(context),
                          const SizedBox(height: 23),
                          Text(
                            '¿Cómo te sientes hoy?',
                            style: EunoraTypography.pageTitleStyle.copyWith(
                              color: _ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            'Registra cómo estás en este momento, sin juicios ni presión.',
                            style: EunoraTypography.captionStyle.copyWith(
                              color: _muted,
                            ),
                          ),
                          const SizedBox(height: 22),

                          _scaleCard(
                            title: 'Tu ánimo',
                            subtitle: '¿Qué emoción describe mejor tu momento?',
                            labels: _moodLabels,
                            selected: _mood,
                            tone: _pink,
                            background: const Color(0xFFFFF2F8),
                            keyPrefix: 'mood_value_',
                            iconFor: (i) => Image.asset(
                              _moodIcons[i],
                              width: 23,
                              height: 23,
                              fit: BoxFit.contain,
                              color: _pink,
                              colorBlendMode: BlendMode.srcIn,
                            ),
                            onSelect: (value) => setState(() => _mood = value),
                          ),

                          const SizedBox(height: 14),

                          _scaleCard(
                            title: 'Tu energía',
                            subtitle: '¿Cuánta energía sientes que tienes?',
                            labels: _energyLabels,
                            selected: _energy,
                            tone: _teal,
                            background: const Color(0xFFF0FBF8),
                            keyPrefix: 'energy_value_',
                            iconFor: (_) => const Icon(
                              Icons.bolt_outlined,
                              color: _teal,
                              size: 23,
                            ),
                            onSelect: (value) =>
                                setState(() => _energy = value),
                          ),

                          const SizedBox(height: 14),
                          _noteCard(),
                          const SizedBox(height: 12),
                          const Text(
                            'La nota se guarda solo en este dispositivo.',
                          ),
                          if (widget.store.api != null) ...[
                            SwitchListTile(
                              key: const ValueKey('wellbeing_share'),
                              contentPadding: EdgeInsets.zero,
                              activeThumbColor: _purple,
                              secondary: IconButton(
                                key: const Key('wellbeing-sharing-info'),
                                tooltip: 'Información sobre tu historial',
                                onPressed: _sharingInfo,
                                icon: const Icon(
                                  Icons.info_outline,
                                  color: _purple,
                                ),
                              ),
                              title: const Text(
                                'Guardar en mi historial de bienestar',
                                style: EunoraTypography.bodyStyle,
                              ),
                              subtitle: Text(
                                _noticeVersion == null
                                    ? 'Puedes guardar en este dispositivo sin conexión.'
                                    : 'Observa tu balance emocional en Analítica.',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: EunoraTypography.captionStyle.copyWith(
                                  color: _muted,
                                ),
                              ),
                              value: _share,
                              onChanged: _saving || _noticeVersion == null
                                  ? null
                                  : (value) => setState(() => _share = value),
                            ),
                          ] else
                            const Text('Se guardará solo en este dispositivo.'),
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              _error!,
                              style: EunoraTypography.bodyStyle.copyWith(
                                color: Colors.red,
                              ),
                            ),
                          ],

                          const SizedBox(height: 22),
                          SizedBox(
                            height: 48,
                            child: FilledButton(
                              key: const ValueKey('mood_energy_save'),
                              onPressed:
                                  _loaded &&
                                      _mood != null &&
                                      _energy != null &&
                                      !_saving
                                  ? _save
                                  : null,
                              style: FilledButton.styleFrom(
                                backgroundColor: _purple,
                                shape: const StadiumBorder(),
                              ),
                              child: _saving
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Guardar registro'),
                            ),
                          ),

                          const SizedBox(height: 12),
                          Text(
                            'Tu registro es personal. Puedes volver a registrar cómo te sientes más tarde.',
                            textAlign: TextAlign.center,
                            style: EunoraTypography.captionStyle.copyWith(
                              color: _muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              SizedBox(
                height: 56,
                child: EunoraBottomNav(
                  selectedIndex: 0,
                  onDestinationSelected: widget.onTabSelected,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _header(BuildContext context) => Row(
    children: [
      IconButton(
        key: const ValueKey('mood_energy_back'),
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(Icons.arrow_back_rounded, color: _ink),
        tooltip: 'Volver a Inicio',
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          'Registrar ánimo y energía',
          maxLines: 2,
          style: EunoraTypography.sectionTitleStyle.copyWith(color: _ink),
        ),
      ),
    ],
  );

  Widget _scaleCard({
    required String title,
    required String subtitle,
    required List<String> labels,
    required int? selected,
    required Color tone,
    required Color background,
    required String keyPrefix,
    required Widget Function(int) iconFor,
    required ValueChanged<int> onSelect,
  }) => Container(
    padding: const EdgeInsets.fromLTRB(12, 16, 12, 17),
    decoration: BoxDecoration(
      color: background,
      border: Border.all(color: tone.withValues(alpha: .24)),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: EunoraTypography.sectionTitleStyle.copyWith(color: _ink),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: EunoraTypography.captionStyle.copyWith(color: _muted),
        ),
        const SizedBox(height: 15),
        Row(
          children: [
            for (var i = 0; i < labels.length; i++) ...[
              if (i > 0) const SizedBox(width: 5),
              Expanded(
                child: Semantics(
                  button: true,
                  selected: selected == i + 1,
                  label: '${labels[i]}, nivel ${i + 1}',
                  child: Material(
                    color: selected == i + 1
                        ? tone.withValues(alpha: .15)
                        : Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: selected == i + 1
                            ? tone
                            : tone.withValues(alpha: .18),
                        width: selected == i + 1 ? 1.5 : 1,
                      ),
                    ),
                    child: InkWell(
                      key: ValueKey('$keyPrefix${i + 1}'),
                      onTap: () => onSelect(i + 1),
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            iconFor(i),
                            const SizedBox(height: 7),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                labels[i],
                                maxLines: 1,
                                textAlign: TextAlign.center,
                                style: EunoraTypography.captionStyle.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: _ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    ),
  );

  Widget _noteCard() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: const Color(0xFFE4E9F0)),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '¿Quieres agregar algo? (opcional)',
          style: EunoraTypography.secondaryStyle.copyWith(
            color: _ink,

            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('mood_energy_note'),
          controller: _note,
          minLines: 2,
          maxLines: 4,
          maxLength: 300,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: '¿Qué ocurrió o qué necesitas ahora?',
            hintStyle: EunoraTypography.captionStyle.copyWith(color: _muted),
            filled: true,
            fillColor: _background,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ],
    ),
  );
}
