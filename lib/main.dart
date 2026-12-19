import 'package:material_ui/material_ui.dart';

import 'ui/app_state.dart';
import 'ui/home.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(FontKnightApp(state: AppState()));
}

class FontKnightApp extends StatelessWidget {
  final AppState state;
  const FontKnightApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xff41a6f6);
    return AppScope(
      state: state,
      child: MaterialApp(
        title: 'FontKnight',
        debugShowCheckedModeBanner: false,
        themeMode: ThemeMode.system,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: seed),
          visualDensity: VisualDensity.standard,
        ),
        darkTheme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark),
          visualDensity: VisualDensity.standard,
        ),
        home: const HomePage(),
      ),
    );
  }
}
