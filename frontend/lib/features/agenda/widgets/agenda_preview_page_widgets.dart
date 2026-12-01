part of '../pages/agenda_preview_page.dart';

class _PreviewRow extends StatelessWidget {
  const _PreviewRow({required this.item});

  final AgendaItem item;

  static Color _categoryColor(AgendaActivityKind kind) => switch (kind) {
    AgendaActivityKind.personal => EunoraTokens.pink400,
    AgendaActivityKind.study => EunoraTokens.blue400,
    AgendaActivityKind.wellbeing => EunoraTokens.purple500,
    AgendaActivityKind.work => EunoraTokens.amber400,
    AgendaActivityKind.other => EunoraTokens.neutral500,
  };

  String _formattedTime(TimeOfDay? value) {
    if (value == null) return '';

    final hours = value.hour.toString().padLeft(2, '0');
    final minutes = value.minute.toString().padLeft(2, '0');

    return '$hours:$minutes';
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: SizedBox(
      height: MediaQuery.sizeOf(context).width < 340 ? 72 : 64,
      child: Row(
        children: [
          SizedBox(
            width: 46,
            child: Text(
              _formattedTime(item.time),
              style: EunoraTypography.captionStyle.copyWith(
                color: EunoraTokens.muted,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: EunoraTokens.border),
                borderRadius: const BorderRadius.only(
                  topRight: Radius.circular(10),
                  bottomRight: Radius.circular(10),
                ),
              ),
              child: Row(
                children: [
                  Container(width: 4, color: _categoryColor(item.kind)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: EunoraTypography.cardTitleStyle.copyWith(
                            color: const Color(0xFF102A31),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          item.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: EunoraTypography.captionStyle.copyWith(
                            color: EunoraTokens.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
