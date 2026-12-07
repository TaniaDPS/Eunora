import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../core/theme/eunora_tokens.dart';

/// Encabezado compartido para Analítica 03.1 / 03.2.
/// Permanece fuera del scroll y conserva exactamente el mismo tamaño y
/// posición de las pestañas al cambiar de pantalla.
class EunoraAnalyticsSectionHeader extends StatelessWidget {
  const EunoraAnalyticsSectionHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selectedTab,
    required this.keyPrefix,
    required this.backKey,
    required this.backIconAsset,
    required this.onBack,
    required this.onSelectTab,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final String selectedTab;
  final String keyPrefix;
  final Key backKey;
  final String backIconAsset;
  final VoidCallback onBack;
  final ValueChanged<String> onSelectTab;
  final Widget? trailing;

  static const _ink = Color(0xFF102A31);
  static const _muted = Color(0xFF667980);
  static const _border = Color(0xFFE4E9F0);
  static const _selected = Color(0xFF0D4547);

  TextStyle _style(double size, FontWeight weight, {Color color = _ink}) =>
      EunoraTypography.bodyStyle.copyWith(
        fontSize: size >= 16
            ? EunoraTokens.fontTitle
            : size >= 11
            ? EunoraTokens.fontSecondary
            : EunoraTokens.fontCaption,
        fontWeight: weight,
        height: 1.25,
        color: color,
      );

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Padding(
        // Una sola fuente para las distancias de 03.1 y 03.2.
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 17),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 31,
                    height: 36,
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: backKey,
                        onTap: onBack,
                        borderRadius: BorderRadius.circular(12),
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: Image.asset(
                            'assets/icons/actions/back.png',
                            width: 22,
                            height: 22,
                            fit: BoxFit.contain,
                            color: const Color(0xFF176B66),
                            colorBlendMode: BlendMode.srcIn,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 15),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _style(16, FontWeight.w600),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          softWrap: false,
                          style: _style(11, FontWeight.w400, color: _muted),
                        ),
                      ],
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                for (final tab in const <String>[
                  'Resumen',
                  'Tiempos',
                  'Bienestar',
                  'Progreso',
                ]) ...[
                  if (tab != 'Resumen') const SizedBox(width: 6),
                  Expanded(
                    child: Material(
                      color: tab == selectedTab ? _selected : Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: const BorderSide(color: _border),
                      ),
                      child: InkWell(
                        key: ValueKey('${keyPrefix}_${tab.toLowerCase()}'),
                        borderRadius: BorderRadius.circular(16),
                        onTap: tab == selectedTab
                            ? null
                            : () => onSelectTab(tab),
                        child: SizedBox(
                          height: 32,
                          child: Center(
                            child: Text(
                              tab,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _style(
                                10,
                                FontWeight.w500,
                                color: tab == selectedTab
                                    ? Colors.white
                                    : _muted,
                              ),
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
      ),
    ),
  );
}
