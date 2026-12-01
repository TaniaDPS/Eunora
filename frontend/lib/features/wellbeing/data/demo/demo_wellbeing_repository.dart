import '../../domain/wellbeing_data.dart';

/// Registros simulados para probar los gráficos y cálculos de patrones.
/// No son estadísticas reales del dispositivo ni del usuario.
class DemoWellbeingRepository implements WellbeingRepository {
  @override
  Future<List<WellbeingRecord>> loadRecords() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final firstDay = today.subtract(const Duration(days: 13));

    const moodScores = [2, 3, 4, 3, 4, 3, 4, 4, 2, 5, 4, 3, 5, 4];
    const energyScores = [2, 3, 3, 4, 4, 3, 5, 3, 2, 4, 3, 3, 5, 4];

    final dailyRecords = List.generate(14, (index) {
      final day = firstDay.add(Duration(days: index));
      final upbeat = moodScores[index] >= 4;

      return WellbeingRecord(
        day: day,
        mood: moodScores[index],
        energy: energyScores[index],
        focusMinutes: upbeat ? 65 : 25,
        focusStartHour: upbeat ? 9 : 15,
        socialMinutes: upbeat ? 38 : 115,
        usedScreensLate: index.isEven,
        meditated: upbeat,
        goalsCompleted: upbeat ? 2 : 0,
      );
    });

    // Observaciones con hora exacta para el gráfico de 24 horas de «Hoy».
    // Los demás datos del repositorio siguen siendo resúmenes diarios.
    const hours = [0, 4, 8, 12, 16, 20];
    const hourlyMood = [3, 4, 5, 3, 4, 4];
    const hourlyEnergy = [2, 3, 4, 3, 4, 3];

    final hourlyRecords = List.generate(hours.length, (index) {
      return WellbeingRecord(
        day: today,
        recordedAt: DateTime(today.year, today.month, today.day, hours[index]),
        mood: hourlyMood[index],
        energy: hourlyEnergy[index],
      );
    });

    return [...dailyRecords, ...hourlyRecords];
  }
}
