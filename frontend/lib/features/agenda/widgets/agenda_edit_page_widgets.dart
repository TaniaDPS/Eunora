part of '../pages/agenda_edit_page.dart';

extension _AgendaEditPageView on _EunoraAgendaEditPageState {
  Widget _buildEditPage(BuildContext context) {
    final matches = _goals.where((goal) => goal.id == _goalId);
    final goalName = matches.isNotEmpty ? matches.first.title : null;
    return Scaffold(
      backgroundColor: const Color(0xFFF7FAF9),
      body: AgendaBackground(
        flipHorizontally: false,
        child: SafeArea(
          child: Column(
            children: [
              const AgendaHeader(
                title: 'Editar actividad',
                subtitle: 'Modifica o elimina una actividad',
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _title.text,
                                  key: const ValueKey('agenda_edit_title'),
                                  maxLines: 2,

                                  style: EunoraTypography.pageTitleStyle
                                      .copyWith(color: EunoraTokens.ink),
                                ),
                              ),
                              IconButton(
                                key: const ValueKey('agenda_edit_rename'),
                                tooltip: 'Editar nombre',
                                onPressed: _editTitle,
                                icon: const Icon(
                                  Icons.edit_outlined,
                                  color: EunoraTokens.muted,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 31),
                          const Row(
                            children: [
                              Expanded(
                                child: _EditLabel('Objetivo relacionado'),
                              ),
                              Text(
                                'Opcional',
                                style: TextStyle(
                                  color: EunoraTokens.muted,
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _InfoCard(
                            key: const ValueKey('agenda_edit_objective'),
                            background: EunoraTokens.amber50,
                            iconPath: 'assets/icons/features/goal.png',
                            iconColor: EunoraTokens.amber700,
                            title:
                                goalName ??
                                (_goalId == null
                                    ? 'Sin objetivo relacionado'
                                    : 'Objetivo no disponible'),
                            assetTint: const Color(0xFF9B8548),
                            borderColor: EunoraTokens.amber300,
                            onTap: _selectGoal,
                            chevron: true,
                          ),
                          const SizedBox(height: 14),
                          _InfoCard(
                            key: const ValueKey('agenda_edit_schedule'),
                            background: EunoraTokens.blue100,
                            iconPath: 'assets/icons/features/clock.png',
                            iconColor: EunoraTokens.blue700,
                            title: _time == null
                                ? 'Sin horario'
                                : 'Hoy · ${_time!.format(context)}',
                            onTap: _changeTime,
                          ),
                          const SizedBox(height: 32),
                          const _EditLabel('Categoría'),
                          const SizedBox(height: 7),
                          Container(
                            height: 52,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              border: Border.all(color: EunoraTokens.border),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const [
                                      EunoraTokens.purple100,
                                      EunoraTokens.blue100,
                                      EunoraTokens.pink100,
                                      EunoraTokens.teal100,
                                      EunoraTokens.neutral100,
                                    ][_kind.index],
                                    borderRadius: BorderRadius.circular(32),
                                  ),
                                  child: Text(
                                    _kind.label,

                                    style: EunoraTypography.captionStyle
                                        .copyWith(
                                          color: EunoraTokens.ink,
                                          fontWeight: FontWeight.w500,
                                        ),
                                  ),
                                ),
                                const Spacer(),
                                TextButton(
                                  key: const ValueKey('agenda_edit_category'),
                                  onPressed: () async {
                                    final kind =
                                        await showModalBottomSheet<
                                          AgendaActivityKind
                                        >(
                                          context: context,
                                          showDragHandle: true,
                                          builder: (ctx) => SafeArea(
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  'Elegir categoría',
                                                  style: EunoraTypography
                                                      .sectionTitleStyle
                                                      .copyWith(
                                                        color: EunoraTokens.ink,
                                                      ),
                                                ),
                                                for (final value
                                                    in AgendaActivityKind
                                                        .values)
                                                  ListTile(
                                                    title: Text(
                                                      value.label,
                                                      style: EunoraTypography
                                                          .bodyStyle
                                                          .copyWith(
                                                            color: EunoraTokens
                                                                .ink,
                                                          ),
                                                    ),
                                                    trailing: _kind == value
                                                        ? const Icon(
                                                            Icons.check,
                                                          )
                                                        : null,
                                                    onTap: () => Navigator.pop(
                                                      ctx,
                                                      value,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        );
                                    if (kind != null && mounted) {
                                      _selectKind(kind);
                                    }
                                  },
                                  child: const Text(
                                    'Editar',
                                    style: TextStyle(
                                      color: EunoraTokens.purple600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 48),
                          AgendaPrimaryButton(
                            label: 'Guardar cambios',
                            onPressed: _save,
                          ),
                          const SizedBox(height: 12),
                          TextButton.icon(
                            key: const ValueKey('agenda_edit_delete'),
                            onPressed: _delete,

                            icon: Image.asset(
                              'assets/icons/actions/trash.png',
                              width: 22,
                              height: 22,
                              color: EunoraTokens.coral600,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => const Icon(
                                Icons.delete_outline,
                                color: EunoraTokens.coral600,
                              ),
                            ),

                            label: const Text('Eliminar actividad'),
                            style: TextButton.styleFrom(
                              foregroundColor: EunoraTokens.coral600,
                            ),
                          ),
                          const SizedBox(height: 65),

                          Text(
                            'Editar no cambia tu objetivo, solo tu plan para hoy.',
                            textAlign: TextAlign.center,
                            style: EunoraTypography.secondaryStyle.copyWith(
                              color: EunoraTokens.muted,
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
      ),
    );
  }
}

class _EditLabel extends StatelessWidget {
  const _EditLabel(this.value);
  final String value;

  @override
  Widget build(BuildContext context) => Text(
    value,
    style: EunoraTypography.sectionTitleStyle.copyWith(color: EunoraTokens.ink),
  );
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    super.key,
    required this.background,
    required this.iconPath,
    required this.iconColor,
    required this.title,
    required this.onTap,
    this.chevron = false,
    this.assetTint,
    this.borderColor,
  });

  final Color background;
  final String iconPath;
  final Color iconColor;
  final String title;
  final VoidCallback onTap;
  final bool chevron;
  final Color? assetTint;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) => Material(
    color: background,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(17),
      side: borderColor == null
          ? BorderSide.none
          : BorderSide(color: borderColor!),
    ),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(17),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 16),
        child: Row(
          children: [
            Image.asset(
              iconPath,
              width: 28,
              height: 28,
              fit: BoxFit.contain,
              color: assetTint,
              colorBlendMode: BlendMode.srcIn,
              errorBuilder: (_, _, _) =>
                  Icon(Icons.info_outline, color: iconColor, size: 28),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: EunoraTypography.cardTitleStyle.copyWith(
                  color: iconColor,
                ),
              ),
            ),
            if (chevron)
              Icon(Icons.chevron_right, color: iconColor)
            else
              Text(
                'Cambiar',
                style: EunoraTypography.captionStyle.copyWith(
                  color: iconColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
