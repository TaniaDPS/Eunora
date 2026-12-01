part of '../profile.dart';

class EunoraDataPage extends StatefulWidget {
  const EunoraDataPage({super.key, this.onTabSelected});

  final ValueChanged<int>? onTabSelected;

  @override
  State<EunoraDataPage> createState() => _EunoraDataPageState();
}

class _EunoraDataPageState extends State<EunoraDataPage> {
  // Acciones del usuario.
  Future<void> _manageData() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Gestionar información',
                textAlign: TextAlign.center,
                style: EunoraTypography.sectionTitleStyle.copyWith(
                  color: EunoraTokens.blue700,
                ),
              ),
              const SizedBox(height: 14),

              for (final entry in [
                ('Objetivos y hábitos', _goalIcon),
                ('Sesiones e intervenciones', _interventionIcon),
                ('Emociones y energía', _emotionIcon),
              ])
                ListTile(
                  leading: Container(
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: EunoraTokens.teal50,
                      shape: BoxShape.circle,
                    ),
                    child: Image.asset(
                      entry.$2,
                      width: 23,
                      height: 23,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.info_outline,
                        color: EunoraTokens.brandTeal,
                        size: 23,
                      ),
                    ),
                  ),
                  title: Text(
                    entry.$1,
                    style: EunoraTypography.bodyStyle.copyWith(
                      fontWeight: FontWeight.w500,
                      color: EunoraTokens.ink,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _showMessage(
                      context,
                      entry.$1,
                      'Esta revisión está simulada y lista '
                      'para conectarse al backend.',
                    );
                  },
                ),

              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('Cerrar'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Composición visual de la página.
  @override
  Widget build(BuildContext context) => EunoraProfileSubpage(
    title: 'Datos de Eunora',
    subtitle: 'Revisa qué información puede orientar tus sugerencias.',
    onTabSelected: widget.onTabSelected,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DataSummaryCard(),
        const SizedBox(height: 18),
        const _SectionTitle('Lo que Eunora puede usar'),
        const SizedBox(height: 8),
        _DataRow(
          iconPath: _goalIcon,
          title: 'Tus objetivos y hábitos',
          subtitle: 'Para acompañar tu progreso',
          value: _ProfileDefaults.goalsAndHabitsDataStatus,
        ),
        _DataRow(
          iconPath: _interventionIcon,
          title: 'Sesiones e intervenciones',
          subtitle: 'Para detectar qué te ayuda',
          value: _ProfileDefaults.sessionsAndInterventionsDataStatus,
        ),
        _DataRow(
          iconPath: _emotionIcon,
          title: 'Emociones y energía',
          subtitle: 'Registro opcional para observar bienestar',
          value: _ProfileDefaults.moodAndEnergyDataStatus,
        ),
        const SizedBox(height: 14),
        const EunoraProfileInfoCard(
          iconPath: _sparklesIcon,
          title: 'Recomendaciones con IA',
          text: 'Eunora busca relaciones en tus patrones. Sus sugerencias orientan, pero no son diagnósticos.',
          color: EunoraTokens.purple50,
          borderColor: EunoraTokens.purple300,
        ),
        const SizedBox(height: 18),
        const _SectionTitle('Gestionar información'),
        const SizedBox(height: 8),
        _ManageDataCard(onTap: _manageData),
      ],
    ),
  );
}
