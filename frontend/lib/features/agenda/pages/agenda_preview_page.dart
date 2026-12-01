import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../domain/agenda_item.dart';
import '../widgets/agenda_shared_widgets.dart';
import '../../../core/theme/eunora_typography.dart';

part '../widgets/agenda_preview_page_widgets.dart';

class EunoraAgendaPreviewPage extends StatelessWidget {
  const EunoraAgendaPreviewPage({
    super.key,
    required this.newItem,
    required this.items,
    required this.projectTime,
  });
  final AgendaItem newItem;
  final List<AgendaItem> items;
  final TimeOfDay projectTime;

  List<AgendaItem> get _itemsForSelectedDate {
    final selectedDate = DateUtils.dateOnly(
      newItem.scheduledDate ?? DateTime.now(),
    );
    return items.where((item) {
      final itemDate = DateUtils.dateOnly(item.scheduledDate ?? DateTime.now());
      return DateUtils.isSameDay(itemDate, selectedDate);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final selectedDayItems = _itemsForSelectedDate;
    final existingProject = selectedDayItems.where(
      (item) => item.id == 'project',
    );
    final project = existingProject.isEmpty ? null : existingProject.first;

    final preview =
        <AgendaItem>[
          newItem.copyWith(time: const TimeOfDay(hour: 9, minute: 0)),
          ...selectedDayItems.where((item) => item.title != 'Trabajo proyecto'),
          AgendaItem(
            id: 'replanned-project',
            title: 'Trabajo proyecto',
            subtitle: 'Estudio',
            kind: AgendaActivityKind.study,
            time: projectTime,
            scheduledDate: newItem.scheduledDate,
          ),
        ]..sort((a, b) {
          final at = a.time == null ? 9999 : a.time!.hour * 60 + a.time!.minute;
          final bt = b.time == null ? 9999 : b.time!.hour * 60 + b.time!.minute;
          return at.compareTo(bt);
        });

    return Scaffold(
      backgroundColor: const Color(0xFFF7FAF9),
      body: AgendaBackground(
        flipHorizontally: false,
        child: SafeArea(
          child: Column(
            children: [
              const AgendaHeader(
                title: 'Así quedaría tu día',
                subtitle: 'Revisa los cambios antes de aplicarlos.',
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
                  child: Column(
                    children: [
                      ...preview.map((item) => _PreviewRow(item: item)),
                      const SizedBox(height: 18),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: EunoraTokens.purple100,
                          borderRadius: BorderRadius.circular(18),
                        ),

                        child: Row(
                          children: [
                            Image.asset(
                              'assets/icons/features/info.png',
                              width: 26,
                              height: 26,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => const Icon(
                                Icons.info_outline,
                                color: EunoraTokens.purple700,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                '1 actividad nueva · 1 actividad reorganizada',
                                style: EunoraTypography.secondaryStyle.copyWith(
                                  color: EunoraTokens.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 38),
                      AgendaPrimaryButton(
                        label: 'Aplicar cambios',
                        onPressed: () {
                          if (project != null) {
                            final projectIndex = items.indexWhere(
                              (item) => item.id == project.id,
                            );
                            if (projectIndex >= 0) {
                              items[projectIndex] = items[projectIndex]
                                  .copyWith(time: projectTime);
                            }
                          }
                          Navigator.pop(context);
                          Navigator.pop(context, newItem);
                        },
                      ),

                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(
                          'Editar propuesta',
                          style: EunoraTypography.bodyStyle.copyWith(
                            color: EunoraTokens.purple600,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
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
