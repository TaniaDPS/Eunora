import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/app_dependencies.dart';
import 'app/eunora_app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Color(0xFFF0F6F8),
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Color(0xFFF7FAF9),
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  runApp(
    EunoraApp(
      dependencies: AppDependencies.forEnvironment(),
      showOnboarding: true,
    ),
  );
}
