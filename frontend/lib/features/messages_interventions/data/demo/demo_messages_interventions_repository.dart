import '../../domain/messages_interventions.dart';

/// Datos ilustrativos basados en Figma. Solo se cargan en modo demo;
/// no son registros reales del usuario ni datos leídos del dispositivo.
class DemoMessagesInterventionsRepository
    extends MessagesInterventionsRepository {
  final List<EunoraMessage> _messages = [
    const EunoraMessage(
      id: 'message-1',
      text: 'Estoy construyendo la vida que quiero paso a paso.',
      triggers: {EunoraMessageTrigger.home},
      active: true,
    ),
    const EunoraMessage(
      id: 'message-2',
      text: 'No necesito hacerlo todo hoy.',
      triggers: {EunoraMessageTrigger.intentionDrift},
      active: true,
    ),
    const EunoraMessage(
      id: 'message-3',
      text: 'Avanzar también es descansar cuando lo necesito.',
      triggers: {EunoraMessageTrigger.intervention},
      active: true,
    ),
    const EunoraMessage(
      id: 'message-4',
      text: 'Mi progreso no tiene que ser perfecto.',
      triggers: {
        EunoraMessageTrigger.home,
        EunoraMessageTrigger.intentionDrift,
      },
      active: true,
    ),
  ];
  final List<EunoraIntervention> _interventions = [
    EunoraIntervention(
      id: 'intervention-1',
      title: 'Respiración guiada',
      status: EunoraInterventionStatus.completed,
      occurredAt: DateTime(2026, 10, 31, 16, 20),
      durationMinutes: 2,
      helped: true,
      reason: 'Detectamos uso continuo y una pausa podía ayudarte a volver a tu intención.',
      response: 'Aceptaste la sugerencia',
      result: 'Completaste los 2 minutos',
      usedInformation: [
        'Uso continuo de aplicaciones',
        'Intención activa del día',
        'Preferencias de intervenciones',
      ],
    ),
    EunoraIntervention(
      id: 'intervention-2',
      title: 'Recordatorio de intención',
      status: EunoraInterventionStatus.postponed,
      occurredAt: DateTime(2026, 10, 31, 12, 45),
      durationMinutes: 0,
      reason: 'Tu actividad se estaba alejando de la intención que elegiste.',
      response: 'Decidiste posponer la sugerencia',
      result: 'La sugerencia quedó pendiente para otro momento',
      usedInformation: ['Intención activa del día', 'Actividad actual'],
    ),
    EunoraIntervention(
      id: 'intervention-3',
      title: 'Pausa sin pantalla',
      status: EunoraInterventionStatus.completed,
      occurredAt: DateTime(2026, 10, 30, 19, 10),
      durationMinutes: 2,
      helped: true,
      reason: 'Una pausa breve podía ayudarte a descansar de las pantallas.',
      response: 'Aceptaste la sugerencia',
      result: 'Completaste los 2 minutos',
      usedInformation: [
        'Tiempo de uso de pantalla',
        'Preferencias de bienestar',
      ],
    ),
    EunoraIntervention(
      id: 'intervention-4',
      title: 'Identificar mi emoción',
      status: EunoraInterventionStatus.rejected,
      occurredAt: DateTime(2026, 10, 30, 15, 30),
      durationMinutes: 0,
      reason: 'Podía ser un buen momento para registrar cómo te sentías.',
      response: 'Decidiste descartar la sugerencia',
      result: 'No se inició ninguna actividad',
      usedInformation: [
        'Registro de ánimo disponible',
        'Preferencias de intervenciones',
      ],
    ),
  ];
  @override
  Future<List<EunoraMessage>> loadMessages() async =>
      List.unmodifiable(_messages);
  @override
  Future<void> saveMessage(EunoraMessage m) async {
    final i = _messages.indexWhere((x) => x.id == m.id);
    if (i < 0) {
      _messages.insert(0, m);
    } else {
      _messages[i] = m;
    }
    notifyListeners();
  }

  @override
  Future<void> deleteMessage(String messageId) async {
    final index = _messages.indexWhere((message) => message.id == messageId);
    if (index < 0) throw StateError('Mensaje no encontrado');
    _messages.removeAt(index);
    notifyListeners();
  }

  @override
  Future<void> setMessageActive({
    required String messageId,
    required bool active,
  }) async {
    final i = _messages.indexWhere((x) => x.id == messageId);
    if (i < 0) throw StateError('Mensaje no encontrado');
    _messages[i] = _messages[i].copyWith(active: active);
    notifyListeners();
  }

  @override
  Future<List<EunoraIntervention>> loadInterventions() async =>
      List.unmodifiable(_interventions);
  @override
  Future<void> updateIntervention(EunoraIntervention item) async {
    final i = _interventions.indexWhere((x) => x.id == item.id);
    if (i < 0) throw StateError('Intervención no encontrada');
    _interventions[i] = item;
    notifyListeners();
  }
}
