import 'package:flutter/material.dart';

import 'screens/home_screen.dart';
import 'services/book_repository.dart';
import 'services/progress_store.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final progress = ProgressStore();
  await progress.init();
  runApp(PhysicsProblemApp(progress: progress));
}

class PhysicsProblemApp extends StatefulWidget {
  const PhysicsProblemApp({super.key, required this.progress});

  final ProgressStore progress;

  @override
  State<PhysicsProblemApp> createState() => _PhysicsProblemAppState();
}

class _PhysicsProblemAppState extends State<PhysicsProblemApp> {
  final BookRepository _repository = BookRepository();
  bool _isDark = false;

  @override
  Widget build(BuildContext context) {
    final seed = const Color(0xFF2563EB);
    return MaterialApp(
      title: '物理学考研竞赛做题',
      debugShowCheckedModeBanner: false,
      themeMode: _isDark ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: seed,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: seed,
        brightness: Brightness.dark,
      ),
      home: HomeScreen(
        repository: _repository,
        progress: widget.progress,
        isDark: _isDark,
        onToggleTheme: () => setState(() => _isDark = !_isDark),
      ),
    );
  }
}
