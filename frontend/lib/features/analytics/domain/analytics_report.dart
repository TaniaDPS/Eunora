class AnalyticsReportData {
  AnalyticsReportData(this.data);
  final Map<String, dynamic> data;
  Map<String, dynamic> get period => data['period'] as Map<String, dynamic>;
  Map<String, dynamic> get comparison =>
      data['comparison'] as Map<String, dynamic>;
  List<Map<String, dynamic>> get daily =>
      (data['daily'] as List).cast<Map<String, dynamic>>();
  List<Map<String, dynamic>> get hourly =>
      (data['hourly'] as List).cast<Map<String, dynamic>>();
  String get zone => data['time_zone'] as String;
  DateTime get first => DateTime.parse(data['start_date'] as String);
  DateTime get last => DateTime.parse(data['end_date'] as String);
  DateTime get generatedAt => DateTime.parse(data['generated_at'] as String);
}

abstract interface class AnalyticsHistoryRepository {
  Future<AnalyticsReportData> loadReport({
    String period = 'week',
    DateTime? start,
    DateTime? end,
  });
}

String analyticsDuration(int? seconds) {
  if (seconds == null) return 'Sin datos';
  final duration = Duration(seconds: seconds);
  if (duration.inHours > 0) {
    return '${duration.inHours} h ${duration.inMinutes % 60} min';
  }
  if (duration.inMinutes > 0) {
    return '${duration.inMinutes} min ${seconds % 60} s';
  }
  return '$seconds s';
}
