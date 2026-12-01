import '../features/goals/data/demo/demo_progress_repository.dart';
import '../features/goals/domain/progress_data.dart';
import '../features/wellbeing/data/demo/demo_wellbeing_repository.dart';
import '../features/wellbeing/domain/wellbeing_data.dart';

abstract final class AnalyticsDestinations {
  static ProgressRepository progress(bool demo) =>
      demo ? DemoProgressRepository() : EmptyProgressRepository();

  static WellbeingRepository wellbeing(bool demo) =>
      demo ? DemoWellbeingRepository() : EmptyWellbeingRepository();

  static ProgressRepository progressForWellbeing(WellbeingRepository source) =>
      progress(source is DemoWellbeingRepository);
}
