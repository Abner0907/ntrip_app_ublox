import 'package:material_ui/material_ui.dart';
import 'screens/home_screen.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const F9pNtripConsoleApp());
}

class F9pNtripConsoleApp extends StatelessWidget {
  const F9pNtripConsoleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ZED-F9P NTRIP Caster Console',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const HomeScreen(),
    );
  }
}
