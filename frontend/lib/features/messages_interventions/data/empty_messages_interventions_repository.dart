import '../domain/messages_interventions.dart';

/// Modo vacío: no inventa datos iniciales, pero conserva los mensajes
/// creados por la persona durante la sesión actual.
class EmptyMessagesInterventionsRepository
    extends MessagesInterventionsRepository {
  final List<EunoraMessage> _messages = [];

  @override
  Future<List<EunoraMessage>> loadMessages() async =>
      List.unmodifiable(_messages);

  @override
  Future<void> saveMessage(EunoraMessage message) async {
    final index = _messages.indexWhere((item) => item.id == message.id);
    if (index < 0) {
      _messages.insert(0, message);
    } else {
      _messages[index] = message;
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
    final index = _messages.indexWhere((item) => item.id == messageId);
    if (index < 0) {
      throw StateError('Mensaje no encontrado: $messageId');
    }
    _messages[index] = _messages[index].copyWith(active: active);
    notifyListeners();
  }

  @override
  Future<List<EunoraIntervention>> loadInterventions() async => const [];
  @override
  Future<void> updateIntervention(EunoraIntervention intervention) async =>
      throw StateError('No hay intervenciones disponibles.');
}
