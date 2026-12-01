import 'package:flutter/material.dart';

import 'android_usage_capture.dart';
import 'usage_capture_controller.dart';

class UsageCaptureGate extends StatefulWidget {
  const UsageCaptureGate({
    super.key,
    required this.controller,
    required this.child,
  });
  final UsageCaptureController controller;
  final Widget child;
  @override
  State<UsageCaptureGate> createState() => _UsageCaptureGateState();
}

class _UsageCaptureGateState extends State<UsageCaptureGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    widget.controller.attach();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      widget.controller.lifecycle(state == AppLifecycleState.resumed);
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Permission state comes from AppOps, including after returning from Settings.
class UsageAccessTile extends StatefulWidget {
  const UsageAccessTile({
    super.key,
    this.platform = const AndroidUsageCapture(),
    this.onChanged,
  });
  final AndroidUsageCapture platform;
  final Future<void> Function()? onChanged;
  @override
  State<UsageAccessTile> createState() => _UsageAccessTileState();
}

class _UsageAccessTileState extends State<UsageAccessTile>
    with WidgetsBindingObserver {
  String _permission = 'checking';
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _read();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _read();
  }

  Future<void> _read() async {
    try {
      final value = await widget.platform.status();
      if (!mounted) return;
      setState(
        () => _permission = value['permission'] as String? ?? 'unavailable',
      );
      await widget.onChanged?.call();
    } catch (_) {
      if (mounted) setState(() => _permission = 'unavailable');
    }
  }

  Future<void> _settings() async {
    setState(() => _busy = true);
    try {
      await widget.platform.openSettings();
      await _read();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No pudimos abrir los ajustes de uso de Android.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    key: const Key('usage-access'),
    title: const Text('Acceso al uso de apps'),
    subtitle: Text(switch (_permission) {
      'granted' =>
        'Concedido por Android. El consentimiento se elige por separado.',
      'denied' => 'No concedido. Puedes habilitarlo en los ajustes de Android.',
      'locked' => 'Desbloquea el dispositivo después del reinicio.',
      'unsupported' => 'Esta captura requiere Android.',
      'checking' => 'Comprobando el permiso real…',
      _ => 'No pudimos comprobar el acceso. No se informa uso cero.',
    }),
    trailing: TextButton(
      onPressed: _busy || _permission == 'unsupported' ? null : _settings,
      child: const Text('Ajustes'),
    ),
  );
}

class UsageCapturePanel extends StatelessWidget {
  const UsageCapturePanel({super.key, required this.controller});
  final UsageCaptureController controller;
  Future<void> _act(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No pudimos actualizar la captura. Reintenta.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final state = controller.snapshot;
      final windows = (state['windows'] as List? ?? []).cast<Map>();
      var observed = 0;
      var missing = 0;
      var excluded = 0;
      var idle = 0;
      for (final window in windows) {
        missing += window['unobserved_ms'] as int? ?? 0;
        excluded += window['excluded_ms'] as int? ?? 0;
        idle += window['idle_ms'] as int? ?? 0;
        for (final category in window['categories'] as List) {
          observed += (category as Map)['duration_ms'] as int;
        }
      }
      final last = state['last_capture_ms'] as int?;
      final read = state['last_read_success_ms'] as int?;
      final settled = state['settled_through_ms'] as int?;
      final ambiguous = state['ambiguity_since_ms'] as int?;
      final confirmed = state['lease_confirmed_at_ms'] as int?;
      final leaseCurrent =
          state['lease_valid'] == true &&
          const ['capturing', 'starting'].contains(state['state']);
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(switch (state['state']) {
                'capturing' => 'Captura activa durante el foco',
                'starting' => 'Iniciando captura…',
                'paused' => 'Captura pausada en este dispositivo',
                'consent_required' => 'Falta consentimiento de procesamiento',
                'session_required' =>
                  'Conecta tu sesión para habilitar la captura',
                'no_active_focus' =>
                  'Captura disponible durante un foco confirmado',
                'unsupported' => 'La captura requiere Android',
                'denied' => 'Falta acceso de uso de Android',
                'locked' => 'Desbloquea el dispositivo después del reinicio',
                'waiting_foreground' => 'Abre Eunora para iniciar la captura',
                'clock_changed' =>
                  'Cambió el reloj. Corrígelo y vuelve a comprobar la captura',
                'background_unavailable' =>
                  'Android no permitió iniciar la captura en segundo plano',
                'confirmation_required' =>
                  'Captura detenida hasta confirmar el consentimiento',
                'unavailable' ||
                'storage_or_platform_error' ||
                'service_stopped' =>
                  'Cobertura interrumpida; no se interpreta como uso cero',
                _ => 'Comprobando la captura…',
              }, key: const Key('usage-capture-state')),
              const SizedBox(height: 8),
              const Text(
                'Durante un foco activo se guardan categorías, tiempos y aperturas en este dispositivo. La captura en segundo plano usa un aviso de Android. Fuera del foco no se monitoriza.',
              ),
              if (windows.isEmpty)
                const Text('Aún no hay ventanas observadas.')
              else ...[
                Text(
                  'Uso observado en otras apps, últimas 24 h: ${observed ~/ 1000} s.',
                ),
                Text(
                  'Sin cobertura dentro de las ventanas: ${missing ~/ 1000} s. Son datos parciales, no el total de uso del teléfono.',
                ),
                Text(
                  'Tiempo excluido de Eunora: ${excluded ~/ 1000} s. Tiempo inactivo o bloqueado: ${idle ~/ 1000} s.',
                ),
              ],
              Text(
                read == null
                    ? 'Última lectura de Android: aún sin confirmar.'
                    : 'Última lectura exitosa de Android: ${DateTime.fromMillisecondsSinceEpoch(read).toLocal()}',
              ),
              if (read != null)
                Text(
                  'Eventos relevantes en la última lectura: ${state['last_read_event_count'] ?? '—'}. Incluye eventos releídos; no son aperturas únicas.',
                ),
              if (settled != null)
                Text(
                  'Estado reconstruido hasta: ${DateTime.fromMillisecondsSinceEpoch(settled).toLocal()}',
                ),
              if (state['read_failed'] == true || state['reader_error'] != null)
                const Text(
                  'La última lectura se interrumpió. No se interpreta como uso cero.',
                ),
              if (state['reconstruction_state'] != null)
                Text(
                  'Reconstrucción: ${switch (state['reconstruction_state']) {
                    'observed' => 'una aplicación externa identificada',
                    'excluded' => 'Eunora identificada; se excluye del uso externo',
                    'idle' => 'pantalla inactiva o bloqueada',
                    'ambiguous' => 'varias actividades candidatas; no se atribuye tiempo',
                    _ => 'sin actividad identificable con suficiente evidencia',
                  }}.',
                ),
              if (ambiguous != null)
                Text(
                  'Ambigüedad persistente desde ${DateTime.fromMillisecondsSinceEpoch(ambiguous).toLocal()}. Candidatos: ${state['active_candidate_count'] ?? '—'}.',
                ),
              if ((state['late_closures_recovered'] as int? ?? 0) > 0)
                Text(
                  'Cierres tardíos recuperados: ${state['late_closures_recovered']}. No se reescriben intervalos ya publicados.',
                ),
              if (confirmed != null) ...[
                Text(
                  'Última confirmación de autorización: ${DateTime.fromMillisecondsSinceEpoch(confirmed).toLocal()}',
                ),
                Text(
                  leaseCurrent
                      ? 'Autorización temporal vigente: ${(state['lease_remaining_ms'] as int? ?? 0) ~/ 1000} s restantes de un máximo de 120 s.'
                      : 'Autorización temporal no vigente; no se consulta uso.',
                ),
              ],
              if (last != null)
                Text(
                  'Última ventana: ${DateTime.fromMillisecondsSinceEpoch(last).toLocal()}',
                ),
              if ((state['dropped_windows'] as int? ?? 0) > 0)
                const Text(
                  'Se alcanzó el límite local y hay ventanas descartadas.',
                ),
              if (controller.error != null) Text(controller.error!),
              const Text(
                'Con tu consentimiento de procesamiento se envían categorías, tiempos y aperturas. No se envían nombres de apps ni eventos individuales. El permiso Android no autoriza entrenamiento.',
              ),
              if (controller.uploader case final upload?) ...[
                Text(
                  'Envíos confirmados: ${upload.snapshot['confirmed']}. Pendientes: ${upload.snapshot['pending']}. Vencidos sin confirmar: ${upload.snapshot['expired']}.',
                  key: const Key('usage-upload-counts'),
                ),
                Text(switch (upload.snapshot['state']) {
                  'idle' => 'Envío al día. Las ventanas recientes se agrupan antes de enviarse.',
                  'sending' => 'Enviando agregados…',
                  'waiting' => 'Envío pendiente; se reintentará respetando el límite del servidor.',
                  'consent_required' =>
                    'Se requiere consentimiento vigente para enviar.',
                  'permission_required' =>
                    'El envío espera el permiso de uso de Android.',
                  'paused' => 'Envío pausado con la captura.',
                  'focus_pending' =>
                    'Sincroniza la sesión de foco antes de enviar.',
                  'session_required' =>
                    'Recupera tu sesión para continuar el envío.',
                  'conflict' => 'El servidor rechazó una métrica. Conservamos el pendiente para revisar y reintentar.',
                  'invalid_data' || 'storage_error' => 'Envío detenido; no pudimos validar o guardar los pendientes.',
                  'unsupported' => 'El envío de captura requiere Android.',
                  _ => 'Comprobando los envíos…',
                }),
                if (upload.error != null) Text(upload.error!),
                TextButton(
                  key: const Key('usage-upload-retry'),
                  onPressed: () => _act(context, upload.retry),
                  child: const Text('Reintentar envío'),
                ),
              ],
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    key: const Key('usage-capture-refresh'),
                    onPressed: () => _act(context, controller.refresh),
                    child: const Text('Comprobar captura'),
                  ),
                  TextButton(
                    key: const Key('usage-capture-pause'),
                    onPressed: () => _act(
                      context,
                      state['paused'] == true
                          ? controller.resume
                          : controller.pause,
                    ),
                    child: Text(
                      state['paused'] == true
                          ? 'Reanudar captura'
                          : 'Pausar captura',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
