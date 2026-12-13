import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/background/background_service.dart';
import 'core/localization/app_strings.dart';
import 'core/notifications/notification_service.dart';
import 'presentation/device/device_screen.dart';
import 'presentation/home/home_screen.dart';
import 'presentation/settings/settings_screen.dart';
import 'presentation/sleep/sleep_screen.dart';
import 'presentation/theme/app_theme.dart';

/// Shared active bottom navigation tab index so screens (e.g. Home -> Sleep) can navigate cleanly.
final navigationTabProvider = StateProvider<int>((ref) => 0);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Custom ErrorWidget to prevent blank white screens on runtime errors
  ErrorWidget.builder = (FlutterErrorDetails details) {
    return Material(
      color: AppPalette.darkPalette.bg,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.info_outline_rounded, color: AppPalette.darkPalette.recoveryModerate, size: 44),
              const SizedBox(height: 16),
              Text(
                'Notice / 提示',
                style: TextStyle(
                  color: AppPalette.darkPalette.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                details.exceptionAsString(),
                textAlign: TextAlign.center,
                style: TextStyle(color: AppPalette.darkPalette.textSecondary, fontSize: 12),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  };

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('[FlutterError] ${details.exceptionAsString()}');
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('[PlatformDispatcherError] $error\n$stack');
    return true;
  };

  try {
    final notificationService = NotificationService();
    await notificationService.initialize();
  } catch (e) {
    debugPrint('[Main] NotificationService error: $e');
  }

  try {
    final backgroundService = BackgroundService();
    await backgroundService.initialize();
  } catch (e) {
    debugPrint('[Main] BackgroundService error: $e');
  }

  runApp(
    const ProviderScope(
      child: PolarSenseApp(),
    ),
  );
}

class PolarSenseApp extends ConsumerWidget {
  const PolarSenseApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp(
      title: strings.appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      home: const MainNavigationShell(),
    );
  }
}

class MainNavigationShell extends ConsumerWidget {
  const MainNavigationShell({super.key});

  static const List<Widget> _screens = [
    HomeScreen(),
    SleepScreen(),
    DeviceScreen(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final currentIndex = ref.watch(navigationTabProvider);
    final p = AppTheme.of(context);

    final overlayStyle = p.isDark
        ? SystemUiOverlayStyle.light.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: p.surface,
            systemNavigationBarIconBrightness: Brightness.light,
          )
        : SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: p.surface,
            systemNavigationBarIconBrightness: Brightness.dark,
          );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Scaffold(
        body: IndexedStack(
          index: currentIndex,
          children: List.generate(_screens.length, (i) {
            return TickerMode(
              enabled: currentIndex == i,
              child: _screens[i],
            );
          }),
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: p.hairline, width: 0.8)),
          ),
          child: NavigationBar(
            selectedIndex: currentIndex,
            onDestinationSelected: (index) {
              ref.read(navigationTabProvider.notifier).state = index;
            },
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.space_dashboard_outlined),
                selectedIcon: const Icon(Icons.space_dashboard_rounded),
                label: strings.tabHome,
              ),
              NavigationDestination(
                icon: const Icon(Icons.bedtime_outlined),
                selectedIcon: const Icon(Icons.bedtime_rounded),
                label: strings.tabSleep,
              ),
              NavigationDestination(
                icon: const Icon(Icons.sensors_outlined),
                selectedIcon: const Icon(Icons.sensors_rounded),
                label: strings.tabSensor,
              ),
              NavigationDestination(
                icon: const Icon(Icons.tune_outlined),
                selectedIcon: const Icon(Icons.tune_rounded),
                label: strings.tabSettings,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
