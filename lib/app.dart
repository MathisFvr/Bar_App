import 'package:material_ui/material_ui.dart';

import 'app_dependencies.dart';
import 'core/config/app_config.dart';
import 'features/bars/presentation/home_screen.dart';

class BarApp extends StatelessWidget {
  const BarApp({super.key, required this.dependencies});

  final AppDependencies dependencies;

  static const Color _seedColor = Color(0xFF3949AB);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: _seedColor),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: _seedColor,
          brightness: Brightness.dark,
        ),
      ),
      home: HomeScreen(dependencies: dependencies),
    );
  }
}
