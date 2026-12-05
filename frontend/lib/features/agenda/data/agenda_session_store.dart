import 'package:flutter/material.dart';

import '../domain/agenda_item.dart';

class AgendaSessionStore extends ChangeNotifier {
  AgendaSessionStore({bool seedDemo = true})
    : items = seedDemo ? _initialItems() : [];

  Future<void> load() async {}
  Future<void> loadDay(DateTime day) => load();
  bool get supportsLocalReplanning => true;
  bool get usesServerData => false;
  DateTime get calendarToday => DateUtils.dateOnly(DateTime.now());

  static List<AgendaItem> _initialItems() {
    final today = DateUtils.dateOnly(DateTime.now());

    return [
      AgendaItem(
        id: 'morning',
        title: 'Rutina de mañana',
        subtitle: 'Personal',
        kind: AgendaActivityKind.personal,
        time: const TimeOfDay(hour: 8, minute: 0),
        completed: true,
        scheduledDate: today,
      ),
      AgendaItem(
        id: 'project',
        title: 'Trabajo proyecto',
        subtitle: 'Estudio',
        kind: AgendaActivityKind.study,
        time: const TimeOfDay(hour: 9, minute: 0),
        scheduledDate: today,
      ),
      AgendaItem(
        id: 'meeting',
        title: 'Reunión de equipo',
        subtitle: 'Estudio',
        kind: AgendaActivityKind.study,
        time: const TimeOfDay(hour: 11, minute: 30),
        scheduledDate: today,
      ),
      AgendaItem(
        id: 'lunch',
        title: 'Almuerzo consciente',
        subtitle: 'Bienestar',
        kind: AgendaActivityKind.wellbeing,
        time: const TimeOfDay(hour: 13, minute: 0),
        scheduledDate: today,
      ),
      AgendaItem(
        id: 'book',
        title: 'Leer un libro',
        subtitle: 'Hábito · 20 min',
        durationMinutes: 20,
        kind: AgendaActivityKind.wellbeing,
        scheduledDate: today,
      ),
      AgendaItem(
        id: 'room',
        title: 'Ordenar mi pieza',
        subtitle: 'Pendiente · 30 min',
        durationMinutes: 30,
        kind: AgendaActivityKind.personal,
        scheduledDate: today,
      ),
      AgendaItem(
        id: 'walk',
        title: 'Caminar y despejarme',
        subtitle: 'Hábito · 30 min',
        durationMinutes: 30,
        kind: AgendaActivityKind.wellbeing,
        scheduledDate: today,
      ),
    ];
  }

  final List<AgendaItem> items;
  void forgetLocalState() {
    items.clear();
    notifyListeners();
  }

  // Agregar una actividad.
  Future<void> add(AgendaItem item) async {
    items.add(item);
    notifyListeners();
  }

  // Actualizar una actividad existente.
  Future<void> update(AgendaItem updated) async {
    final index = items.indexWhere((item) => item.id == updated.id);

    if (index == -1) return;

    items[index] = updated;
    notifyListeners();
  }

  // Eliminar una actividad.
  Future<void> remove(String id) async {
    final previousLength = items.length;

    items.removeWhere((item) => item.id == id);

    if (items.length != previousLength) {
      notifyListeners();
    }
  }

  // Cambiar el estado de una actividad.
  Future<void> toggleCompleted(String id) async {
    final index = items.indexWhere((item) => item.id == id);

    if (index == -1) return;

    items[index] = items[index].copyWith(completed: !items[index].completed);

    notifyListeners();
  }
}
