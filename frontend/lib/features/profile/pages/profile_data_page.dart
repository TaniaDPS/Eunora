import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../profile.dart'
    show
        EunoraProfileSubpage,
        EunoraProfileCard,
        EunoraProfileInfoCard,
        EunoraProfileToggleRow;
import '../../../core/theme/eunora_typography.dart';
import '../../../core/theme/eunora_tokens.dart';

import '../../../core/privacy/profile_privacy.dart';

class EunoraProfileDataPage extends StatefulWidget {
  const EunoraProfileDataPage({
    super.key,
    required this.privacy,
    this.onTabSelected,
  });
  final ProfilePrivacy privacy;
  final ValueChanged<int>? onTabSelected;
  @override
  State<EunoraProfileDataPage> createState() => _EunoraProfileDataPageState();
}

class _EunoraProfileDataPageState extends State<EunoraProfileDataPage> {
  bool includeLocalTexts = false, exporting = false;
  String? prepared, exportError;

  Future<void> _export() async {
    setState(() {
      exporting = true;
      prepared = null;
      exportError = null;
    });
    try {
      final value = await widget.privacy.exportJson(
        includeLocalTexts: includeLocalTexts,
      );
      if (mounted) setState(() => prepared = value);
    } catch (_) {
      if (mounted) {
        setState(
          () => exportError = 'No pudimos preparar una copia completa. No se exportó una respuesta parcial. Reintenta.',
        );
      }
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  Future<void> _save() async {
    final content = prepared;
    if (content == null) return;
    try {
      final saved = await widget.privacy.savePreparedExport(content);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              saved ? 'Copia guardada en el archivo elegido.' : 'Guardado cancelado o no disponible. También puedes copiar el JSON.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => exportError = 'No pudimos guardar el archivo. La copia sigue preparada para reintentar.',
        );
      }
    }
  }

  Future<void> _delete() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Eliminar el perfil y sus datos?'),
        content: const Text(
          'Se borrarán los datos de este perfil en el servidor y en este dispositivo: textos, notas, registros, colas y avisos. No se puede deshacer. Exporta una copia antes si quieres conservarla. Cerrar sesión o revocar un consentimiento son acciones diferentes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('confirm-profile-deletion'),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Eliminar definitivamente'),
          ),
        ],
      ),
    );
    if (accepted == true) {
      setState(() => prepared = null);
      await widget.privacy.deleteProfile();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.privacy,
    builder: (context, _) {
      final privacy = widget.privacy;
      return PopScope(
        canPop: !privacy.busy && !privacy.pending,
        child: EunoraProfileSubpage(
          title: 'Tus datos y privacidad',
          subtitle: 'Tú decides qué conservar y compartir.',
          canPop: !privacy.pending && !privacy.busy,
          onTabSelected: widget.onTabSelected,
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (privacy.pending) ...[
                  const Text(
                    'Borrado pendiente de confirmación',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'La captura, los avisos y los envíos de este perfil están detenidos. Una respuesta perdida no confirma ni cancela el borrado. Conservamos una clave privada para consultar el recibo sin crear otro perfil.',
                  ),
                  FilledButton(
                    key: const Key('retry-profile-deletion'),
                    onPressed: privacy.busy ? null : privacy.retryDeletion,
                    child: const Text('Comprobar borrado y terminar limpieza'),
                  ),
                ] else if (privacy.receipt != null) ...[
                  const Text(
                    'Perfil eliminado',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                  ),
                  const Text(
                    'El servidor confirmó el borrado y se completó la limpieza de este dispositivo. Este recibo no permite recuperar los datos.',
                  ),
                  SelectableText(
                    'Recibo: ${privacy.receipt!['receipt_id']}\nFecha: ${privacy.receipt!['completed_at']}',
                  ),
                  FilledButton(
                    key: const Key('continue-after-deletion'),
                    onPressed: privacy.busy
                        ? null
                        : () async {
                            await privacy.continueWithoutProfile();
                            if (context.mounted) {
                              Navigator.of(context).popUntil((r) => r.isFirst);
                            }
                          },
                    child: const Text('Volver al inicio sin perfil'),
                  ),
                ] else ...[
                  const EunoraProfileInfoCard(
                    iconPath: 'assets/icons/actions/download.png',
                    title: 'Descargar una copia propia',
                    text: 'La copia reúne tus datos del servidor y el historial numérico guardado en este teléfono. No contiene credenciales, claves de recuperación ni datos de otros perfiles.',
                    color: EunoraTokens.purple50,
                    borderColor: EunoraTokens.purple300,
                  ),
                  const SizedBox(height: 12),
                  EunoraProfileToggleRow(
                    key: const Key('export-local-texts'),
                    iconPath: 'assets/icons/features/eunora_eye.png',
                    title: 'Incluir textos y notas',
                    subtitle:
                        'Solo en tu copia local. Nunca se suben al servidor.',
                    value: includeLocalTexts,
                    onChanged: exporting
                        ? null
                        : (v) => setState(() {
                            includeLocalTexts = v == true;
                            prepared = null;
                          }),
                  ),
                  FilledButton(
                    key: const Key('prepare-profile-export'),
                    style: FilledButton.styleFrom(
                      backgroundColor: EunoraTokens.brandPurple,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    onPressed: exporting || privacy.busy ? null : _export,
                    child: Text(
                      exporting ? 'Preparando copia…' : 'Preparar copia JSON',
                    ),
                  ),
                  if (prepared != null)
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: _save,
                          child: const Text('Guardar archivo'),
                        ),
                        TextButton(
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: prepared!),
                            );
                          },
                          child: const Text('Copiar JSON'),
                        ),
                      ],
                    ),
                  if (exportError != null)
                    Text(exportError!, key: const Key('profile-export-error')),
                  const SizedBox(height: 18),
                  EunoraProfileCard(
                    child: ExpansionTile(
                      title: Text(
                        'Retención y eliminación',
                        style: EunoraTypography.cardTitleStyle,
                      ),
                      children: [
                        Text(
                          'Métricas, sesiones de foco terminadas, pausas terminadas y bienestar: 90 días. Bundles candidatos, recibos recuperables y backups: 30 días según la política operativa. Los objetivos, hábitos y textos se conservan hasta que los borres. Retirar consentimiento no desentrena automáticamente un modelo; se revisa su procedencia antes de reutilizarlo.',
                          style: EunoraTypography.secondaryStyle,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    key: const Key('delete-profile'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: EunoraTokens.coral700,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    onPressed: privacy.busy || exporting ? null : _delete,
                    child: const Text('Eliminar perfil y todos sus datos'),
                  ),
                ],
                if (privacy.busy)
                  const Center(child: CircularProgressIndicator()),
                if (privacy.error != null)
                  Text(
                    privacy.error!,
                    key: const Key('profile-deletion-error'),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
