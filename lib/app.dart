import 'package:material_ui/material_ui.dart';

import 'app_dependencies.dart';
import 'core/config/app_config.dart';
import 'core/l10n/app_localizations.dart';
import 'features/bars/presentation/home_screen.dart';

class BarApp extends StatelessWidget {
  const BarApp({super.key, required this.dependencies});

  final AppDependencies dependencies;

  static const Color _seedColor = Color(0xFF3949AB);

  @override
  Widget build(BuildContext context) {
    final settings = dependencies.settingsStore;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        return MaterialApp(
          title: AppConfig.appName,
          debugShowCheckedModeBanner: false,
          themeMode: settings.themeMode,
          locale: settings.locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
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
      },
    );
  }
}
