import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../profile.dart'
    show
        EunoraDataPage,
        EunoraProfileSubpage,
        EunoraProfileCard,
        EunoraProfileInfoCard,
        EunoraProfileToggleRow;
import '../../../core/theme/eunora_typography.dart';
import '../../../core/theme/eunora_tokens.dart';

import '../../../core/privacy/profile_privacy.dart';
import '../../../core/usage/usage_capture_controller.dart';

enum ProfileDataSection { overview, download, deletion, pause }

class EunoraProfileDataPage extends StatefulWidget {
  const EunoraProfileDataPage({
    super.key,
    required this.privacy,
    this.onTabSelected,
    this.usageCapture,
    this.section = ProfileDataSection.overview,
  });
  final ProfilePrivacy privacy;
  final UsageCaptureController? usageCapture;
  final ProfileDataSection section;
  final ValueChanged<int>? onTabSelected;
  @override
  State<EunoraProfileDataPage> createState() => _EunoraProfileDataPageState();
}

class _EunoraProfileDataPageState extends State<EunoraProfileDataPage> {
  bool includeLocalTexts = false, exporting = false;
  String? prepared, exportError;
  int _exportRevision = 0;

  bool _pauseBusy = false;
  String? _pauseError;
  bool _deletionAcknowledged = false;

  @override
  void initState() {
    super.initState();
    widget.privacy.api.sessions.addListener(_invalidateExport);
    if (widget.section == ProfileDataSection.pause) {
      widget.usageCapture?.refresh();
    }
  }

  void _invalidateExport() {
    _exportRevision++;
    if (mounted) {
      setState(() {
        prepared = null;
        _deletionAcknowledged = false;
        exporting = false;
      });
    }
  }

  @override
  void dispose() {
    _exportRevision++;
    widget.privacy.api.sessions.removeListener(_invalidateExport);
    super.dispose();
  }

  Future<void> _copy() async {
    final content = prepared;
    if (content == null) return;
    final revision = _exportRevision;
    final owner = (jsonDecode(content) as Map)['remote']['profile_id'];
    final current = await widget.privacy.api.sessions.localProfileId();
    if (!mounted || revision != _exportRevision || content != prepared) return;
    if (current != owner ||
        widget.privacy.pending ||
        widget.privacy.busy ||
        widget.privacy.api.sessions.canStartNew) {
      _invalidateExport();
      return;
    }
    try {
      await Clipboard.setData(ClipboardData(text: content));
    } catch (_) {
      if (mounted) {
        setState(() => exportError = 'No pudimos copiar los datos. Reintenta.');
      }
    }
  }

  void _open(ProfileDataSection section) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => EunoraProfileDataPage(
          privacy: widget.privacy,
          usageCapture: widget.usageCapture,
          section: section,
          onTabSelected: widget.onTabSelected,
        ),
      ),
    );
  }

  Widget _action(
    String title,
    String description,
    IconData icon,
    VoidCallback onTap, {
    bool danger = false,
  }) => EunoraProfileCard(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      leading: Icon(
        icon,
        color: danger ? EunoraTokens.coral700 : EunoraTokens.brandTeal,
      ),
      title: Text(
        title,
        style: EunoraTypography.bodyStyle.copyWith(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(description, style: EunoraTypography.secondaryStyle),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );

  List<Widget> _overview() => [
    _action(
      'Lo que Eunora conoce',
      'Consulta tus datos y para qué se utilizan.',
      Icons.folder_outlined,
      () {
        Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => EunoraDataPage(
              privacy: widget.privacy,
              onTabSelected: widget.onTabSelected,
            ),
          ),
        );
      },
    ),
    const SizedBox(height: 16),
    Text('Control de tus datos', style: EunoraTypography.sectionTitleStyle),
    const SizedBox(height: 8),
    _action(
      'Pausar recopilación',
      'Pausa o reanuda el registro de uso de aplicaciones.',
      Icons.pause_circle_outline,
      () => _open(ProfileDataSection.pause),
    ),
    _action(
      'Descargar mis datos',
      'Prepara una copia en formato JSON.',
      Icons.download_outlined,
      () => _open(ProfileDataSection.download),
    ),
    _action(
      'Eliminar perfil y datos',
      'Revisa qué se borrará antes de confirmar.',
      Icons.delete_outline,
      () => _open(ProfileDataSection.deletion),
      danger: true,
    ),
  ];

  ButtonStyle _dataActionStyle(Color color) => FilledButton.styleFrom(
    backgroundColor: color,
    foregroundColor: Colors.white,
    minimumSize: const Size.fromHeight(52),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    textStyle: EunoraTypography.cardTitleStyle,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
  );

  Future<void> _refreshPause() async {
    final capture = widget.usageCapture;

    if (_pauseBusy ||
        capture == null ||
        widget.privacy.busy ||
        widget.privacy.pending ||
        widget.privacy.receipt != null) {
      return;
    }

    setState(() {
      _pauseBusy = true;
      _pauseError = null;
    });

    try {
      await capture.refresh();

      if (mounted && capture.error != null) {
        setState(() {
          _pauseError =
              'No pudimos actualizar el estado. Inténtalo nuevamente.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _pauseError =
              'No pudimos actualizar el estado. Inténtalo nuevamente.';
        });
      }
    } finally {
      if (mounted) setState(() => _pauseBusy = false);
    }
  }

  Future<void> _changePause(UsageCaptureController capture, bool paused) async {
    if (_pauseBusy || widget.privacy.busy || widget.privacy.pending) return;
    setState(() {
      _pauseBusy = true;
      _pauseError = null;
    });
    try {
      if (paused) {
        await capture.resume();
      } else {
        await capture.pause();
      }
      if (!mounted) return;
      final status = capture.snapshot;
      final confirmed =
          status['paused'] == !paused && (paused || status['running'] == false);
      if (!confirmed || capture.error != null) {
        setState(() {
          _pauseError = 'No pudimos confirmar el cambio. Desliza hacia abajo para actualizar o reintenta.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _pauseError = 'No pudimos confirmar el cambio. Reintenta.',
        );
      }
    } finally {
      if (mounted) setState(() => _pauseBusy = false);
    }
  }

  Widget _pause() {
    final capture = widget.usageCapture;
    if (capture == null) {
      return const Text(
        'La captura de uso no está disponible en este dispositivo.',
      );
    }
    return ListenableBuilder(
      listenable: capture,
      builder: (context, _) {
        final status = capture.snapshot;
        final paused = status['paused'] == true;
        final state = status['state'];
        final available =
            status['permission'] == 'granted' &&
            {
              'paused',
              'capturing',
              'starting',
              'no_active_focus',
              'waiting_foreground',
            }.contains(state);
        final needsConsent = state == 'consent_required';
        final stateLabel = needsConsent
            ? 'Falta autorizar Estadísticas de uso en Permisos.'
            : paused
            ? 'Captura pausada'
            : status['permission'] == 'unsupported'
            ? 'La captura no está disponible en este dispositivo.'
            : status['permission'] == 'denied'
            ? 'Falta conceder el permiso de uso de apps.'
            : available
            ? 'Captura habilitada'
            : 'No pudimos confirmar el estado de la captura. Actualiza para comprobarlo.';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const EunoraProfileInfoCard(
              iconPath: 'assets/icons/actions/pause.png',
              title: 'Tú decides cuándo registrar',
              text: 'Pausa el registro de uso de otras apps, dentro y fuera de Enfoque. Puedes reanudarlo cuando quieras sin volver a aceptar una autorización vigente.',
              color: EunoraTokens.teal50,
              borderColor: EunoraTokens.teal200,
              iconBackground: EunoraTokens.teal100,
              spacious: true,
            ),
            const SizedBox(height: 24),
            Text(
              'Lo que se conserva',
              style: EunoraTypography.sectionTitleStyle,
            ),
            const SizedBox(height: 8),
            Text(
              'Tus datos anteriores no se borran. Puedes seguir registrando bienestar, objetivos y hábitos.',
              style: EunoraTypography.bodyStyle.copyWith(
                color: EunoraTokens.textSecondary,
              ),
            ),
            const SizedBox(height: 20),
            EunoraProfileCard(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Estado del registro',
                      style: EunoraTypography.secondaryStyle,
                    ),
                    const SizedBox(height: 6),
                    Text(stateLabel, style: EunoraTypography.cardTitleStyle),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: _dataActionStyle(EunoraTokens.brandTeal),
              key: const Key('profile-capture-toggle'),
              onPressed:
                  _pauseBusy ||
                      !available ||
                      needsConsent ||
                      widget.privacy.busy ||
                      widget.privacy.pending
                  ? null
                  : () => _changePause(capture, paused),
              child: Text(
                _pauseBusy
                    ? 'Comprobando…'
                    : paused
                    ? 'Reanudar captura'
                    : 'Pausar captura',
              ),
            ),
            if (_pauseError != null) Text(_pauseError!),
            const SizedBox(height: 16),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 12),
              title: Text(
                'Sobre los datos ya recogidos',
                style: EunoraTypography.secondaryStyle,
              ),
              children: [
                Text(
                  'La pausa detiene el registro y los envíos pendientes. Los datos anteriores se conservan; al reanudar, no se recupera el uso durante la pausa. Esta pausa no retira tus autorizaciones.',
                  style: EunoraTypography.secondaryStyle.copyWith(
                    color: EunoraTokens.textSecondary,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Future<void> _export() async {
    final revision = ++_exportRevision;
    setState(() {
      exporting = true;
      prepared = null;
      exportError = null;
    });
    try {
      final value = await widget.privacy.exportJson(
        includeLocalTexts: includeLocalTexts,
      );
      if (mounted && revision == _exportRevision) {
        setState(() => prepared = value);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => exportError = 'No pudimos preparar una copia completa. No se exportó una respuesta parcial. Reintenta.',
        );
      }
    } finally {
      if (mounted && revision == _exportRevision) {
        setState(() => exporting = false);
      }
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
    if (!_deletionAcknowledged) return;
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
    if (accepted == true && mounted && _deletionAcknowledged) {
      setState(() {
        prepared = null;
        _deletionAcknowledged = false;
      });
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
          title: switch (widget.section) {
            ProfileDataSection.overview => 'Datos y privacidad',
            ProfileDataSection.download => 'Descargar mis datos',
            ProfileDataSection.deletion => 'Eliminar perfil y datos',
            ProfileDataSection.pause => 'Pausar recopilación',
          },
          subtitle: switch (widget.section) {
            ProfileDataSection.overview =>
              'Consulta tu información y decide cómo gestionarla.',
            ProfileDataSection.pause => 'Tómate una pausa del registro de uso.',
            ProfileDataSection.download =>
              'Guarda una copia de tu información.',
            ProfileDataSection.deletion => 'Esta acción no se puede deshacer.',
          },
          canPop: !privacy.pending && !privacy.busy,
          onTabSelected: widget.onTabSelected,
          onRefresh:
              widget.section == ProfileDataSection.pause &&
                  widget.usageCapture != null
              ? _refreshPause
              : null,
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
                  if (widget.section == ProfileDataSection.overview)
                    ..._overview(),
                  if (widget.section == ProfileDataSection.pause) _pause(),
                  if (widget.section == ProfileDataSection.download) ...[
                    const EunoraProfileInfoCard(
                      iconPath: 'assets/icons/actions/download.png',
                      title: 'Una copia para ti',
                      text: 'Reúne los datos de tu perfil y el historial de bienestar guardado en este teléfono.',
                      color: EunoraTokens.purple50,
                      borderColor: EunoraTokens.purple200,
                      iconBackground: EunoraTokens.purple100,
                      spacious: true,
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Personaliza tu copia',
                      style: EunoraTypography.sectionTitleStyle,
                    ),
                    const SizedBox(height: 12),
                    EunoraProfileToggleRow(
                      key: const Key('export-local-texts'),
                      iconPath: 'assets/icons/features/eunora_eye.png',
                      title: 'Incluir textos y notas',
                      subtitle: 'Solo en esta copia',
                      value: includeLocalTexts,
                      onChanged: exporting
                          ? null
                          : (v) => setState(() {
                              includeLocalTexts = v == true;
                              prepared = null;
                            }),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Añade los textos y notas de este teléfono al archivo, sin enviarlos al servidor.',
                      style: EunoraTypography.secondaryStyle.copyWith(
                        color: EunoraTokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'La copia no incluye contraseñas ni datos de otros perfiles. Se guarda en formato JSON.',
                      style: EunoraTypography.secondaryStyle.copyWith(
                        color: EunoraTokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      key: const Key('prepare-profile-export'),
                      style: _dataActionStyle(EunoraTokens.brandPurple),
                      onPressed: exporting || privacy.busy ? null : _export,
                      child: Text(
                        exporting ? 'Preparando copia…' : 'Preparar copia JSON',
                      ),
                    ),
                    if (prepared != null) ...[
                      const SizedBox(height: 20),
                      Text(
                        'Tu copia está lista',
                        style: EunoraTypography.sectionTitleStyle,
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: _save,
                        child: const Text('Guardar archivo'),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: privacy.busy || privacy.pending
                            ? null
                            : _copy,
                        child: const Text('Copiar JSON'),
                      ),
                    ],
                    if (exportError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        exportError!,
                        key: const Key('profile-export-error'),
                      ),
                    ],
                  ],
                  if (widget.section == ProfileDataSection.deletion) ...[
                    const EunoraProfileInfoCard(
                      iconPath: 'assets/icons/actions/trash.png',
                      title: 'Se eliminarán tu perfil y sus datos',
                      text: 'Esta acción no se puede deshacer. Si quieres conservar una copia, descárgala antes de continuar.',
                      color: EunoraTokens.coral50,
                      borderColor: EunoraTokens.coral200,
                      iconBackground: EunoraTokens.coral100,
                      spacious: true,
                    ),
                    const SizedBox(height: 18),
                    const SizedBox(height: 16),
                    EunoraProfileCard(
                      child: CheckboxListTile(
                        key: const Key('acknowledge-profile-deletion'),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        activeColor: EunoraTokens.coral700,
                        value: _deletionAcknowledged,
                        onChanged: privacy.busy || exporting
                            ? null
                            : (value) => setState(() {
                                _deletionAcknowledged = value == true;
                              }),
                        title: Text(
                          'Entiendo que se eliminará mi perfil y no podré recuperar estos datos.',
                          style: EunoraTypography.bodyStyle,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      key: const Key('delete-profile'),
                      style: _dataActionStyle(EunoraTokens.coral700),
                      onPressed:
                          privacy.busy || exporting || !_deletionAcknowledged
                          ? null
                          : _delete,
                      child: const Text('Eliminar perfil y todos sus datos'),
                    ),
                  ],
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
