import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Registros de origen: nunca almacenar una conclusión o gráfico como imagen.
/// [day] identifica el día calendario; [recordedAt] conserva la hora exacta
/// cuando el registro corresponde a una observación horaria.
class WellbeingRecord {
  const WellbeingRecord({
    required this.day,
    this.recordedAt,
    this.mood,
    this.energy,
    this.focusMinutes,
    this.focusStartHour,
    this.focusSecondsByHour,
    this.socialMinutes,
    this.usedScreensLate,
    this.meditated,
    this.goalsCompleted,
  });

  final DateTime day;
  final DateTime? recordedAt;

  /// Escala 1..5. null significa no registrado; jamás equivale a cero.
  final int? mood;
  final int? energy;
  final int? focusMinutes;
  final int? focusStartHour;

  /// Effective focus seconds actually observed in each local clock hour.
  final Map<int, int>? focusSecondsByHour;
  final int? socialMinutes;
  final bool? usedScreensLate;
  final bool? meditated;
  final int? goalsCompleted;
}

abstract class WellbeingRepository {
  Future<List<WellbeingRecord>> loadRecords();
}

class EmptyWellbeingRepository implements WellbeingRepository {
  @override
  Future<List<WellbeingRecord>> loadRecords() async => const [];
}

enum WellbeingPeriod { today, week, month, custom }

enum WellbeingMetric { mood, energy }

enum WellbeingPatternCategory { focus, wellbeing, habits }

class WellbeingPattern {
  const WellbeingPattern(
    this.id,
    this.title,
    this.description,
    this.iconAsset,
    this.category,
  );

  final String id;
  final String title;
  final String description;
  final String iconAsset;
  final WellbeingPatternCategory category;

  int get iconColorValue => switch (id) {
    'best-focus-hours' => 0xFFCA9540,
    'rest' => 0xFF456EAB,
    'mood' => 0xFFE996A6,
    'meditation' => 0xFF8B7ED8,
    'social' => 0xFFE996A6,
    _ => 0xFF176B66,
  };
}

class WellbeingPatternColors {
  static const focus = Color(0xFFCA9540);
  static const rest = Color(0xFF456EAB);
  static const mood = Color(0xFFB6538F);
  static const meditation = Color(0xFF8B7ED8);
  static const social = Color(0xFFE996A6);

  static Color fromId(String id) => switch (id) {
    'best-focus-hours' => focus,
    'rest' => rest,
    'mood' => mood,
    'meditation' => meditation,
    'social' => social,
    _ => const Color(0xFF176B66),
  };
}

/// Las conclusiones son descriptivas, no causales; se omiten con evidencia insuficiente.
class WellbeingAnalysis {
  WellbeingAnalysis(List<WellbeingRecord> input)
    : records = List.unmodifiable(input);

  final List<WellbeingRecord> records;

  static DateTime _date(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static int _dateKey(DateTime value) =>
      value.year * 10000 + value.month * 100 + value.day;

  List<WellbeingRecord> between(DateTime from, DateTime to) =>
      records.where((record) {
        final date = _date(record.day);
        return !date.isBefore(_date(from)) && !date.isAfter(_date(to));
      }).toList()..sort((a, b) => a.day.compareTo(b.day));

  static double? mean(Iterable<int?> values) {
    final valid = values.whereType<int>().toList();
    if (valid.isEmpty) return null;
    return valid.reduce((a, b) => a + b) / valid.length;
  }

  static double? _standardDeviation(Iterable<int?> values) {
    final valid = values.whereType<int>().toList();
    if (valid.length < 2) return null;
    final average = valid.reduce((a, b) => a + b) / valid.length;
    final variance =
        valid
            .map((value) => math.pow(value - average, 2))
            .reduce((a, b) => a + b) /
        valid.length;
    return math.sqrt(variance);
  }

  List<WellbeingPattern> patterns(List<WellbeingRecord> period) {
    // Los registros horarios alimentan el gráfico de 24 horas. Para patrones
    // diarios se priorizan los resúmenes diarios y así no contar un mismo día
    // varias veces por tener varias observaciones horarias.
    final daily = <int, WellbeingRecord>{
      for (final record in period.where((r) => r.recordedAt == null))
        _dateKey(record.day): record,
    };
    final observations = period.where((r) => r.recordedAt != null).toList()
      ..sort((a, b) => a.recordedAt!.compareTo(b.recordedAt!));
    for (final observation in observations) {
      final old = daily[_dateKey(observation.day)] ?? observation;
      daily[_dateKey(observation.day)] = WellbeingRecord(
        day: old.day,
        mood: observation.mood ?? old.mood,
        energy: observation.energy ?? old.energy,
        focusMinutes: old.focusMinutes,
        focusStartHour: old.focusStartHour,
        socialMinutes: old.socialMinutes,
        usedScreensLate: old.usedScreensLate,
        meditated: old.meditated,
        goalsCompleted: old.goalsCompleted,
      );
    }
    final source = daily.values.toList();
    final result = <WellbeingPattern>[];

    // 1. Horario con más tiempo registrado: misma evidencia que el detalle.
    final focus = FocusHourEvidence.fromRecords(period);
    if (focus != null) {
      final hour = focus.bestHour.toString().padLeft(2, '0');
      result.add(
        WellbeingPattern(
          'best-focus-hours',
          'Horario de mayor foco',
          'Registraste más tiempo de enfoque alrededor de las $hour:00 (${focus.daysWithFocus} días con enfoque).',
          'assets/icons/decorative/star.png',
          WellbeingPatternCategory.focus,
        ),
      );
    }

    // 2. Relaciona el uso de pantallas durante la noche con la energía
    // registrada al día siguiente (no con la energía del mismo día).
    final dailyByDate = <int, WellbeingRecord>{
      for (final record in source) _dateKey(record.day): record,
    };
    final energyAfterLateScreens = <int>[];
    final energyAfterNoLateScreens = <int>[];

    for (final record in source) {
      final usedLate = record.usedScreensLate;
      if (usedLate == null) continue;

      final nextDay = DateTime(
        record.day.year,
        record.day.month,
        record.day.day + 1,
      );
      final nextEnergy = dailyByDate[_dateKey(nextDay)]?.energy;
      if (nextEnergy == null) continue;

      if (usedLate) {
        energyAfterLateScreens.add(nextEnergy);
      } else {
        energyAfterNoLateScreens.add(nextEnergy);
      }
    }

    final lateMean = mean(energyAfterLateScreens);
    final noLateMean = mean(energyAfterNoLateScreens);

    if (energyAfterLateScreens.length >= 2 &&
        energyAfterNoLateScreens.length >= 2 &&
        lateMean != null &&
        noLateMean != null &&
        noLateMean > lateMean) {
      final difference = (noLateMean - lateMean).toStringAsFixed(1);
      final description =
          'La energía declarada media fue $difference puntos mayor al día siguiente en los registros sin pantallas tardías. Es una asociación descriptiva.';

      result.add(
        WellbeingPattern(
          'rest',
          'Pantallas tardías y energía declarada',
          description,
          'assets/icons/decorative/moon.png',
          WellbeingPatternCategory.wellbeing,
        ),
      );
    }

    // 3. Ánimo y objetivos completados.
    final goals = source
        .where((record) => record.goalsCompleted != null && record.mood != null)
        .toList();
    final completedGoals = goals
        .where((record) => record.goalsCompleted! > 0)
        .toList();
    final noCompletedGoals = goals
        .where((record) => record.goalsCompleted == 0)
        .toList();
    final completedMood = mean(completedGoals.map((record) => record.mood));
    final notCompletedMood = mean(
      noCompletedGoals.map((record) => record.mood),
    );

    if (completedGoals.length >= 2 &&
        noCompletedGoals.length >= 2 &&
        completedMood != null &&
        notCompletedMood != null &&
        completedMood > notCompletedMood) {
      result.add(
        const WellbeingPattern(
          'mood',
          'Ánimo registrado',
          'Tu ánimo promedio fue mayor los días que completaste tus objetivos.',
          'assets/icons/decorative/heart.png',
          WellbeingPatternCategory.wellbeing,
        ),
      );
    }

    // 4. Meditación, objetivos y estabilidad del ánimo.
    final meditation = source
        .where(
          (record) =>
              record.meditated != null &&
              record.goalsCompleted != null &&
              record.mood != null,
        )
        .toList();
    final meditated = meditation
        .where((record) => record.meditated == true)
        .toList();
    final notMeditated = meditation
        .where((record) => record.meditated == false)
        .toList();
    final meditatedGoals = mean(
      meditated.map((record) => record.goalsCompleted),
    );
    final notMeditatedGoals = mean(
      notMeditated.map((record) => record.goalsCompleted),
    );
    final meditatedMoodStability = _standardDeviation(
      meditated.map((record) => record.mood),
    );
    final notMeditatedMoodStability = _standardDeviation(
      notMeditated.map((record) => record.mood),
    );

    if (meditated.length >= 2 &&
        notMeditated.length >= 2 &&
        meditatedGoals != null &&
        notMeditatedGoals != null &&
        meditatedMoodStability != null &&
        notMeditatedMoodStability != null &&
        meditatedGoals > notMeditatedGoals &&
        meditatedMoodStability < notMeditatedMoodStability) {
      result.add(
        const WellbeingPattern(
          'meditation',
          'Meditación y objetivos registrados',
          'Los días con meditación guiada completaste más objetivos y tu ánimo fue más estable.',
          'assets/icons/decorative/lotus.png',
          WellbeingPatternCategory.habits,
        ),
      );
    }

    // 5. Menos tiempo en redes y ánimo promedio.
    final social = source
        .where((record) => record.socialMinutes != null && record.mood != null)
        .toList();

    if (social.length >= 6) {
      final sorted = [...social]
        ..sort((a, b) => a.socialMinutes!.compareTo(b.socialMinutes!));
      // Do not split identical usage values into different groups.
      final cuts = [
        for (var i = 2; i <= sorted.length - 2; i++)
          if (sorted[i - 1].socialMinutes! < sorted[i].socialMinutes!) i,
      ];
      if (cuts.isEmpty) return result;
      final split = cuts.reduce(
        (a, b) => (a * 2 - sorted.length).abs() <= (b * 2 - sorted.length).abs()
            ? a
            : b,
      );
      final lowerUsage = sorted.take(split).toList();
      final higherUsage = sorted.skip(split).toList();
      final lowerMood = mean(lowerUsage.map((record) => record.mood));
      final higherMood = mean(higherUsage.map((record) => record.mood));

      if (lowerUsage.length >= 2 &&
          higherUsage.length >= 2 &&
          lowerMood != null &&
          higherMood != null &&
          lowerUsage.last.socialMinutes! < higherUsage.first.socialMinutes! &&
          lowerMood > higherMood) {
        result.add(
          const WellbeingPattern(
            'social',
            'Uso de redes y ánimo registrado',
            'En los días con menos tiempo en redes sociales, registraste un ánimo promedio más alto.',
            'assets/icons/decorative/heart.png',
            WellbeingPatternCategory.wellbeing,
          ),
        );
      }
    }

    return result;
  }
}

/// Shared descriptive evidence: four distinct days and one unique maximum.
class FocusHourEvidence {
  const FocusHourEvidence._(
    this.bestHour,
    this.secondsByHour,
    this.daysWithFocus,
  );

  final int bestHour;
  final Map<int, int> secondsByHour;
  final int daysWithFocus;

  static FocusHourEvidence? fromRecords(List<WellbeingRecord> records) {
    final byDay = <int, WellbeingRecord>{};
    for (final record in records) {
      if (record.recordedAt != null) continue;
      byDay[WellbeingAnalysis._dateKey(record.day)] = record;
    }
    final totals = <int, int>{};
    var days = 0;
    for (final record in byDay.values) {
      final hour = record.focusStartHour;
      final minutes = record.focusMinutes;
      final values =
          record.focusSecondsByHour ??
          (hour != null && minutes != null
              ? {hour: minutes * 60}
              : <int, int>{});
      var hasFocus = false;
      for (final entry in values.entries) {
        if (entry.key < 0 || entry.key > 23 || entry.value <= 0) continue;
        hasFocus = true;
        totals.update(
          entry.key,
          (value) => value + entry.value,
          ifAbsent: () => entry.value,
        );
      }
      if (hasFocus) days++;
    }
    if (days < 4) return null;
    final maximum = totals.values.reduce(math.max);
    final winners = totals.entries
        .where((entry) => entry.value == maximum)
        .toList();
    if (winners.length != 1) return null;
    return FocusHourEvidence._(
      winners.single.key,
      Map.unmodifiable(totals),
      days,
    );
  }
}
