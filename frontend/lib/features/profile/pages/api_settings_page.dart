import 'package:flutter/material.dart';

import '../profile.dart'
    show
        EunoraProfileSubpage,
        EunoraProfileCard,
        EunoraProfileInfoCard,
        EunoraProfileToggleRow,
        EunoraProfileConsentRow;
import '../../onboarding/pages/onboarding_accompaniment_page.dart';
import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/api_settings.dart';
import '../../../core/usage/usage_capture_controller.dart';
import '../../../core/usage/usage_capture_widgets.dart';
import '../../../core/reminders/local_reminders.dart';
import '../../../core/reminders/reminder_widgets.dart';

enum ApiSettingsSection { privacy, preferences, notifications }

class EunoraApiSettingsPage extends StatefulWidget {
  const EunoraApiSettingsPage({
    super.key,
    required this.settings,
    this.section = ApiSettingsSection.preferences,
    this.onboarding,
    this.onCompleted,
    this.onOpenHistory,
    this.usageCapture,
    this.reminders,
    this.onTabSelected,
  });
  final ValueChanged<int>? onTabSelected;
  final ApiSettings settings;
  final ApiSettingsSection section;
  final Json? onboarding;
  final VoidCallback? onCompleted;
  final Future<void> Function()? onOpenHistory;
  final UsageCaptureController? usageCapture;
  final LocalReminders? reminders;

  @override
  State<EunoraApiSettingsPage> createState() => _EunoraApiSettingsPageState();
}

class _EunoraApiSettingsPageState extends State<EunoraApiSettingsPage> {
  Json? _preferences;
  List<Json> _consents = [];
  final Map<String, bool> _consentChanges = {};
  final Json _changes = {};
  String? _error;
  bool _busy = false;
  late Json _onboarding;

  @override
  void initState() {
    super.initState();
    _onboarding = {...?widget.onboarding};
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final values = await Future.wait<dynamic>([
        widget.settings.preferences(),
        widget.settings.consents(),
      ]);
      if (!mounted) return;
      setState(() {
        _preferences = values[0] as Json;
        _consents = values[1] as List<Json>;
        _changes.clear();
        _consentChanges.clear();
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiException
              ? error.message
              : 'No pudimos cargar tus ajustes. Reintenta.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  dynamic _value(String key) =>
      _changes.containsKey(key) ? _changes[key] : _preferences![key];

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.onboarding != null) {
        await widget.settings.prepareOnboarding(_onboarding);
      }
      for (final entry in _consentChanges.entries) {
        Object? captureFailure;
        if (entry.key == 'usage_metrics_processing' && !entry.value) {
          try {
            await widget.usageCapture?.pause();
          } catch (error) {
            captureFailure = error;
          }
        }
        final state = _consents.singleWhere(
          (s) => s['consent_type'] == entry.key,
        );
        await widget.settings.setConsent(
          entry.key,
          entry.value,
          noticeVersion: state['required_notice_version'] as String,
        );
        if (captureFailure != null) {
          await widget.usageCapture?.refresh();
          throw const ApiException(
            null,
            'El consentimiento se revocó en el servidor, pero no pudimos confirmar la captura local. Vuelve a comprobarla.',
          );
        }
        if (entry.key == 'usage_metrics_processing' && entry.value) {
          await widget.usageCapture?.resume();
        }
      }
      if (_changes.isNotEmpty) {
        await widget.settings.updatePreferences(_changes);
      }
      if (widget.onboarding != null) {
        await widget.settings.saveOnboarding(_onboarding);
        if (mounted) widget.onCompleted?.call();
      } else {
        await _load();
        if (mounted && _error == null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('Ajustes guardados')));
        }
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiException ? error.message : 'No pudimos guardar todos los cambios. Reintenta para confirmar el estado.',
        );
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_error!)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _quietHours() async {
    final from = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 22, minute: 0),
    );
    if (from == null || !mounted) return;
    final until = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 8, minute: 0),
    );
    if (until == null || !mounted) return;
    String clock(TimeOfDay t) =>
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:00';
    setState(() {
      _changes['quiet_start'] = clock(from);
      _changes['quiet_end'] = clock(until);
    });
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 10),
    child: Text(
      text,
      style: EunoraTypography.sectionTitleStyle.copyWith(
        color: EunoraTokens.ink,
      ),
    ),
  );

  Widget _switch(String key, String title, String description, String icon) =>
      EunoraProfileToggleRow(
        key: Key('settings-$key'),
        iconPath: 'assets/icons/$icon.png',
        title: title,
        subtitle: description,
        value: _value(key) as bool,
        onChanged: _busy ? null : (v) => setState(() => _changes[key] = v),
      );

  Widget _consent(Json state) {
    final type = state['consent_type'] as String;
    return EunoraProfileConsentRow(
      state: state,
      pending: _consentChanges[type] == true,
      value: _consentChanges[type] ?? (state['is_active'] == true),
      onChanged: _busy
          ? null
          : (value) => setState(() => _consentChanges[type] = value),
    );
  }

  Widget _privacy({required bool onboarding}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const EunoraProfileInfoCard(
        iconPath: 'assets/icons/features/security.png',
        title: 'Tus decisiones sobre datos',
        text: 'Los permisos del teléfono no autorizan a Eunora a procesar tus datos. Estas elecciones son independientes, opcionales y pertenecen a tu perfil. Puedes continuar sin activarlas.',
        color: EunoraTokens.purple50,
        borderColor: EunoraTokens.purple300,
      ),
      _heading('Qué quieres compartir'),
      for (final state in _consents.where(
        (s) => s['consent_type'] != 'privacy_notice',
      ))
        _consent(state),
      if (!onboarding) ...[
        _heading('Permisos del dispositivo'),
        EunoraProfileCard(
          child: UsageAccessTile(onChanged: widget.usageCapture?.refresh),
        ),
        if (widget.usageCapture != null)
          EunoraProfileCard(
            child: ListTile(
              key: const Key('capture-info'),
              title: Text(
                'Captura durante el foco',
                style: EunoraTypography.cardTitleStyle,
              ),
              subtitle: Text(
                'Consulta el estado y gestiona los envíos.',
                style: EunoraTypography.captionStyle,
              ),
              trailing: const Icon(
                Icons.info_outline,
                color: EunoraTokens.brandPurple,
              ),
              onTap: () => showDialog<void>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Captura durante el foco'),
                  content: SizedBox(
                    width: 400,
                    child: SingleChildScrollView(
                      child: UsageCapturePanel(
                        controller: widget.usageCapture!,
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('Cerrar'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),
        const EunoraProfileInfoCard(
          iconPath: 'assets/icons/features/notification.png',
          text: 'Puedes gestionar el permiso de avisos en Notificaciones.',
        ),
      ],
    ],
  );

  Widget _preferencesContent() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _switch(
        'suggestions_enabled',
        'Permitir sugerencias',
        'Puedes desactivarlas sin perder tus registros.',
        'decorative/sparkles',
      ),
      _heading('Cuándo acompañarte'),
      _switch(
        'intention_deviation_enabled',
        'Al desviarme de mi intención',
        'Según tu elección y con consentimiento vigente.',
        'features/compass',
      ),
      const EunoraProfileInfoCard(
        iconPath: 'assets/icons/features/clock.png',
        text: 'Las sugerencias por tiempo seguido y patrones aún no están disponibles.',
      ),
      _heading('Qué tipo de apoyo prefieres'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final entry in const {
            'brief': 'Breve',
            'reflective': 'Reflexivo',
            'practical': 'Práctico',
            'disabled': 'Sin apoyo automático',
          }.entries)
            ChoiceChip(
              key: Key('support-${entry.key}'),
              label: Text(entry.value),
              selected: _value('support_style') == entry.key,
              selectedColor: EunoraTokens.purple200,
              backgroundColor: Colors.white,
              side: BorderSide(
                color: _value('support_style') == entry.key
                    ? EunoraTokens.purple400
                    : EunoraTokens.border,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              labelStyle: EunoraTypography.captionStyle.copyWith(
                color: EunoraTokens.ink,
              ),
              onSelected: _busy
                  ? null
                  : (_) =>
                        setState(() => _changes['support_style'] = entry.key),
            ),
        ],
      ),
      _heading('A tu ritmo'),
      EunoraProfileCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Máximo en 24 horas: ${_value('max_per_24_hours')}',
              style: EunoraTypography.cardTitleStyle,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  key: const Key('limit-decrease'),
                  onPressed: _busy || (_value('max_per_24_hours') as int) <= 0
                      ? null
                      : () => setState(
                          () => _changes['max_per_24_hours'] =
                              (_value('max_per_24_hours') as int) - 1,
                        ),
                  icon: const Icon(
                    Icons.remove_circle_outline,
                    color: EunoraTokens.brandPurple,
                  ),
                ),
                Text(
                  '${_value('max_per_24_hours')}',
                  style: EunoraTypography.sectionTitleStyle,
                ),
                IconButton(
                  key: const Key('limit-increase'),
                  onPressed: _busy || (_value('max_per_24_hours') as int) >= 20
                      ? null
                      : () => setState(
                          () => _changes['max_per_24_hours'] =
                              (_value('max_per_24_hours') as int) + 1,
                        ),
                  icon: const Icon(
                    Icons.add_circle_outline,
                    color: EunoraTokens.brandPurple,
                  ),
                ),
              ],
            ),
            Text(
              'Una nueva intención aplica su frecuencia elegida: 6, 4 o 1.',
              style: EunoraTypography.captionStyle,
            ),
          ],
        ),
      ),
      EunoraProfileCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Horario silencioso', style: EunoraTypography.cardTitleStyle),
            Text(
              '${_value('quiet_start') ?? 'Sin horario'} — ${_value('quiet_end') ?? ''}',
              style: EunoraTypography.secondaryStyle,
            ),
            Wrap(
              children: [
                TextButton(
                  onPressed: _busy ? null : _quietHours,
                  child: const Text('Elegir horario'),
                ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _changes['quiet_start'] = null;
                          _changes['quiet_end'] = null;
                        }),
                  child: const Text('Quitar horario'),
                ),
              ],
            ),
            TextFormField(
              initialValue: _value('time_zone') as String,
              decoration: const InputDecoration(
                labelText: 'Zona horaria',
                helperText: 'Por ejemplo: America/Santiago',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(14)),
                ),
              ),
              enabled: !_busy,
              onChanged: (v) => _changes['time_zone'] = v,
            ),
          ],
        ),
      ),
      EunoraProfileCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Pausa de sugerencias',
              style: EunoraTypography.cardTitleStyle,
            ),
            Text(
              _value('paused_until')?.toString() ?? 'Sin pausa',
              style: EunoraTypography.secondaryStyle,
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(
                      () => _changes['paused_until'] =
                          _value('paused_until') == null
                          ? DateTime.now()
                                .toUtc()
                                .add(const Duration(hours: 1))
                                .toIso8601String()
                          : null,
                    ),
              child: Text(
                _value('paused_until') == null ? 'Pausar 1 hora' : 'Reanudar',
              ),
            ),
          ],
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final onboarding = widget.onboarding != null;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) ...[
          Text(
            _error!,
            key: const Key('settings-error'),
            style: EunoraTypography.secondaryStyle.copyWith(
              color: EunoraTokens.coral700,
            ),
          ),
          TextButton(
            onPressed: _busy ? null : _load,
            child: const Text('Volver a cargar'),
          ),
        ],
        if (_preferences == null && _busy)
          const Center(child: CircularProgressIndicator()),
        if (_preferences != null) ...[
          if (onboarding || widget.section == ApiSettingsSection.privacy)
            _privacy(onboarding: onboarding),
          if (!onboarding && widget.section == ApiSettingsSection.preferences)
            _preferencesContent(),
          if (!onboarding &&
              widget.section == ApiSettingsSection.notifications) ...[
            _switch(
              'notifications_enabled',
              'Quiero recibir recordatorios',
              'Tú eliges los avisos; Android gestiona el permiso.',
              'features/notification',
            ),
            _heading('Qué quieres recibir'),
            if (widget.reminders != null)
              ReminderControls(controller: widget.reminders!, enabled: !_busy)
            else
              const EunoraProfileInfoCard(
                iconPath: 'assets/icons/features/notification.png',
                text: 'Los avisos locales están disponibles en Android.',
              ),
          ],
          if (widget.onOpenHistory != null)
            OutlinedButton.icon(
              onPressed: _busy ? null : widget.onOpenHistory,
              icon: const Icon(Icons.history),
              label: const Text('Ver mis intervenciones'),
            ),
          if (!onboarding) ...[
            const SizedBox(height: 20),
            FilledButton(
              key: const Key('settings-save'),
              onPressed: _busy ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: EunoraTokens.brandPurple,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              child: Text(_busy ? 'Guardando…' : 'Guardar cambios'),
            ),
          ],
        ],
      ],
    );
    return PopScope(
      canPop: !onboarding && !_busy,
      child: onboarding
          ? EunoraOnboardingAccompanimentPage(
              confirmation: content,
              confirmationBusy: _busy,
              onConfirm: _preferences == null ? null : _save,
            )
          : EunoraProfileSubpage(
              title: switch (widget.section) {
                ApiSettingsSection.privacy => 'Privacidad y consentimientos',
                ApiSettingsSection.preferences =>
                  'Intervenciones y sugerencias',
                ApiSettingsSection.notifications => 'Notificaciones',
              },
              subtitle: 'Tú decides cómo acompañarte.',
              canPop: !_busy,
              onTabSelected: widget.onTabSelected,
              child: content,
            ),
    );
  }
}
