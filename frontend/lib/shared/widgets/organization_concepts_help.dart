import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/eunora_tokens.dart';
import '../../core/theme/eunora_typography.dart';

/// Una ayuda común para crear objetivos y hábitos. La primera visita destaca
/// la guía; consultarla nunca bloquea ni modifica el formulario.
class OrganizationConceptsHelp extends StatefulWidget {
  const OrganizationConceptsHelp({
    super.key,
    required this.isCreating,
    this.compact = false,
  });

  final bool isCreating;
  final bool compact;
  static const seenKey = 'eunora.organization_concepts_seen.v1';

  @override
  State<OrganizationConceptsHelp> createState() =>
      _OrganizationConceptsHelpState();
}

class _OrganizationConceptsHelpState extends State<OrganizationConceptsHelp> {
  bool _seen = false;
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    _readPreference();
  }

  Future<void> _readPreference() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (mounted &&
          (preferences.getBool(OrganizationConceptsHelp.seenKey) ?? false)) {
        setState(() => _seen = true);
      }
    } catch (_) {
      // La ayuda sigue disponible si el almacenamiento local no responde.
    }
  }

  Future<void> _open() async {
    if (_showing) return;
    _showing = true;
    FocusScope.of(context).unfocus();
    try {
      final understood = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: EunoraTokens.surface,
        constraints: BoxConstraints(
          maxWidth: 440,
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (context) => const _OrganizationConceptsDialog(),
      );
      if (understood != true || !mounted) return;
      setState(() => _seen = true);
      try {
        final preferences = await SharedPreferences.getInstance();
        await preferences.setBool(OrganizationConceptsHelp.seenKey, true);
      } catch (_) {
        // No impedir el uso del editor por un fallo de preferencias.
      }
    } finally {
      _showing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final highlight = widget.isCreating && !_seen;
    if (widget.compact) {
      return IconButton(
        key: const ValueKey('organization_concepts_help'),
        tooltip: 'Ayuda sobre organización',
        onPressed: _open,
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.all(4),
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        icon: Icon(
          highlight ? Icons.help_rounded : Icons.help_outline_rounded,
          color: EunoraTokens.purple600,
          size: 20,
        ),
      );
    }
    return Material(
      color: highlight ? EunoraTokens.purple100 : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(EunoraTokens.radiusLg),
      ),
      child: InkWell(
        key: const ValueKey('organization_concepts_help'),
        borderRadius: BorderRadius.circular(EunoraTokens.radiusLg),
        onTap: _open,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Image.asset(
                'assets/icons/features/info.png',
                width: 20,
                height: 20,
                color: EunoraTokens.purple600,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  highlight
                      ? '¿Objetivo, tarea o hábito?'
                      : 'Ayuda sobre organización',
                  style: EunoraTypography.secondaryStyle.copyWith(
                    color: EunoraTokens.purple700,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Icon(
                Icons.chevron_right,
                size: 20,
                color: EunoraTokens.purple600,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OrganizationConceptsDialog extends StatelessWidget {
  const _OrganizationConceptsDialog();

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      key: const ValueKey('organization_concepts_dialog'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 32,
              height: 4,
              decoration: BoxDecoration(
                color: EunoraTokens.neutral400,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  '¿Qué estás creando?',
                  style: EunoraTypography.sectionTitleStyle.copyWith(
                    color: EunoraTokens.ink,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('organization_concepts_close'),
                tooltip: 'Cerrar',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(
                  Icons.close,
                  color: EunoraTokens.ink,
                  size: 20,
                ),
              ),
            ],
          ),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _ConceptRow(
                    title: 'Objetivo',
                    description: 'Un resultado que quieres alcanzar.',
                    example: 'Terminar un informe este mes.',
                    asset: 'assets/icons/features/goal.png',
                    background: EunoraTokens.teal100,
                    color: EunoraTokens.teal700,
                  ),
                  const SizedBox(height: 8),
                  const _ConceptRow(
                    title: 'Tarea',
                    description:
                        'Una acción concreta para avanzar en un objetivo.',
                    example: 'Redactar la introducción del informe.',
                    asset: 'assets/icons/features/task.png',
                    background: EunoraTokens.pink100,
                    color: EunoraTokens.pink600,
                  ),
                  const SizedBox(height: 8),
                  const _ConceptRow(
                    title: 'Hábito',
                    description: 'Una acción que repites en el tiempo.',
                    example: 'Salir a caminar todos los días.',
                    asset: 'assets/icons/features/habit.png',
                    background: EunoraTokens.blue100,
                    color: EunoraTokens.blue600,
                  ),
                  const SizedBox(height: 8),
                  const _ConceptRow(
                    title: 'Intención',
                    description: 'La dirección personal que quieres cuidar.',
                    example: 'Usar las redes sociales con más conciencia.',
                    asset: 'assets/icons/features/compass.png',
                    background: EunoraTokens.amber100,
                    color: EunoraTokens.amber700,
                  ),
                  const Divider(height: 20, color: EunoraTokens.border),
                  Text(
                    'Plazo del objetivo',
                    style: EunoraTypography.sectionTitleStyle.copyWith(
                      color: EunoraTokens.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const _ConceptRow(
                    title: 'Fecha objetivo',
                    description: 'Día en que esperas alcanzar tu objetivo.',
                    asset: 'assets/icons/navigation/calendar.png',
                    background: EunoraTokens.purple100,
                    color: EunoraTokens.purple600,
                  ),
                  const SizedBox(height: 8),
                  const _ConceptRow(
                    title: 'Continuo',
                    description: 'No tiene una fecha final; puedes mantenerlo en el tiempo.',
                    asset: 'assets/icons/decorative/infinity.png',
                    background: EunoraTokens.teal100,
                    color: EunoraTokens.teal700,
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: EunoraTokens.purple100,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.info_outline,
                          size: 17,
                          color: EunoraTokens.purple600,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'En Agenda organizas tus actividades. Los minutos de enfoque se eligen al iniciar una sesión, no al definir el plazo.',
                            style: EunoraTypography.captionStyle.copyWith(
                              color: EunoraTokens.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            key: const ValueKey('organization_concepts_understood'),
            style: FilledButton.styleFrom(
              backgroundColor: EunoraTokens.brandPurple,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(44),
              shape: const StadiumBorder(),
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Entendido'),
          ),
        ],
      ),
    ),
  );
}

class _ConceptRow extends StatelessWidget {
  const _ConceptRow({
    required this.title,
    required this.description,
    this.example,
    required this.asset,
    required this.background,
    required this.color,
  });

  final String title;
  final String description;
  final String? example;
  final String asset;
  final Color background;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 36,
        height: 36,
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(EunoraTokens.radiusMd),
        ),
        child: Image.asset(asset, color: color, fit: BoxFit.contain),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: EunoraTypography.cardTitleStyle.copyWith(color: color),
            ),
            Text(
              description,
              style: EunoraTypography.secondaryStyle.copyWith(
                color: EunoraTokens.ink,
              ),
            ),
            if (example != null)
              Text(
                'Ej. $example',
                style: EunoraTypography.captionStyle.copyWith(
                  color: EunoraTokens.textSecondary,
                ),
              ),
          ],
        ),
      ),
    ],
  );
}
