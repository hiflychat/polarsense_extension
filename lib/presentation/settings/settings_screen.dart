import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/background/background_service.dart';
import '../../core/localization/app_strings.dart';
import '../../features/health_sync/health_export_service.dart';
import '../../features/sedentary/sedentary_notifier.dart';
import '../theme/app_theme.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final BackgroundService _backgroundService = BackgroundService();
  final HealthExportService _healthService = HealthExportService();

  bool _isBackgroundActive = false;
  bool _isSyncingAll = false;

  @override
  void initState() {
    super.initState();
    _isBackgroundActive = _backgroundService.isRunning;
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final p = AppTheme.of(context);
    final currentLanguage = ref.watch(appLanguageProvider);
    final currentTheme = ref.watch(themeModeProvider);
    final alertThresholdMinutes = ref.watch(
      sedentaryStatusProvider.select((s) => s.alertThresholdMinutes),
    );
    final nightQuietEnabled = ref.watch(
      sedentaryStatusProvider.select((s) => s.nightQuietEnabled),
    );

    return Scaffold(
      appBar: AppBar(
        title: Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(strings.settingsTitle),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // 1. Appearance & Language Card
          _buildSectionHeader(strings.appearanceSetting, p),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.appearanceSetting,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.textPrimary),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ThemeMode>(
                      showSelectedIcon: false,
                      style: SegmentedButton.styleFrom(
                        backgroundColor: p.surfaceAlt,
                        selectedBackgroundColor: p.accent,
                        selectedForegroundColor: p.onAccent,
                        foregroundColor: p.textSecondary,
                        side: BorderSide(color: p.hairline),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      segments: [
                        ButtonSegment(value: ThemeMode.system, label: Text(strings.themeSystem, style: const TextStyle(fontSize: 12.5))),
                        ButtonSegment(value: ThemeMode.light, label: Text(strings.themeLight, style: const TextStyle(fontSize: 12.5))),
                        ButtonSegment(value: ThemeMode.dark, label: Text(strings.themeDark, style: const TextStyle(fontSize: 12.5))),
                      ],
                      selected: {currentTheme},
                      onSelectionChanged: (set) {
                        if (set.isNotEmpty) {
                          ref.read(themeModeProvider.notifier).setThemeMode(set.first);
                        }
                      },
                    ),
                  ),
                  const Divider(height: 28),
                  Text(
                    strings.languageSetting,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.textPrimary),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<AppLanguage>(
                      showSelectedIcon: false,
                      style: SegmentedButton.styleFrom(
                        backgroundColor: p.surfaceAlt,
                        selectedBackgroundColor: p.accent,
                        selectedForegroundColor: p.onAccent,
                        foregroundColor: p.textSecondary,
                        side: BorderSide(color: p.hairline),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      segments: [
                        ButtonSegment(value: AppLanguage.zh, label: Text(strings.simplifiedChinese, style: const TextStyle(fontSize: 12.5))),
                        ButtonSegment(value: AppLanguage.en, label: Text(strings.english, style: const TextStyle(fontSize: 12.5))),
                      ],
                      selected: {currentLanguage},
                      onSelectionChanged: (set) {
                        if (set.isNotEmpty) {
                          ref.read(appLanguageProvider.notifier).setLanguage(set.first);
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 22),

          // 2. Sedentary & Night Quiet Card
          _buildSectionHeader(strings.sedentaryTracker, p),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.sedentaryAlertInterval,
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: p.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    strings.walkingResetTip,
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [30, 45, 60, 90].map((minutes) {
                      final isSelected = alertThresholdMinutes == minutes;
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(right: minutes == 90 ? 0 : 8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => ref.read(sedentaryStatusProvider.notifier).setThreshold(minutes),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: isSelected ? p.accent : p.surfaceAlt,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '$minutes ${strings.min}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: isSelected ? p.onAccent : p.textSecondary,
                                  fontFeatures: AppTheme.tabularFigures,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const Divider(height: 26),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      strings.nightQuietModeTitle,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.textPrimary),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        strings.nightQuietModeDesc,
                        style: TextStyle(fontSize: 11.5, color: p.textMuted, height: 1.4),
                      ),
                    ),
                    value: nightQuietEnabled,
                    activeColor: p.accent,
                    onChanged: (val) {
                      ref.read(sedentaryStatusProvider.notifier).setNightQuietEnabled(val);
                    },
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 22),

          // 3. Health Ecosystem & Background Service
          _buildSectionHeader(strings.healthPermissions, p),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: p.heart.withOpacity(p.isDark ? 0.14 : 0.10),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(Icons.favorite_rounded, color: p.heart, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              Platform.isIOS
                                  ? (strings.isZh ? 'Apple 健康' : 'Apple HealthKit')
                                  : (strings.isZh ? 'Google Health Connect' : 'Google Health Connect'),
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.textPrimary),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              strings.healthPermissionsDesc,
                              style: TextStyle(fontSize: 11.5, color: p.textMuted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.accent,
                          side: BorderSide(color: p.accent.withOpacity(0.5)),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () => _healthService.requestPermissions(),
                        child: Text(strings.requestAuth, style: const TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _isSyncingAll ? null : () => _syncAllSessions(strings, p),
                      icon: _isSyncingAll
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2, color: p.onAccent),
                            )
                          : const Icon(Icons.sync_rounded, size: 17),
                      label: Text(strings.syncAllSessions, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    ),
                  ),
                  const Divider(height: 26),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      strings.backgroundExecution,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.textPrimary),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        strings.backgroundDesc,
                        style: TextStyle(fontSize: 11.5, color: p.textMuted, height: 1.4),
                      ),
                    ),
                    value: _isBackgroundActive,
                    activeColor: p.accent,
                    onChanged: (val) async {
                      if (val) {
                        await _backgroundService.startService();
                      } else {
                        await _backgroundService.stopService();
                      }
                      setState(() => _isBackgroundActive = _backgroundService.isRunning);
                    },
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 22),

          // 4. About Card
          _buildSectionHeader(strings.aboutPolarSense, p),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.aboutAppName,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: p.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${strings.version} 1.0.20 · Sleep Engine v2 · Polar BLE SDK 7.12.0',
                    style: TextStyle(fontSize: 12, color: p.accent, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    strings.aboutAppSubtitle,
                    style: TextStyle(fontSize: 12, color: p.textMuted, height: 1.45),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, AppPalette p) {
    return Padding(
      padding: const EdgeInsets.only(left: 6, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: p.textMuted,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Future<void> _syncAllSessions(AppStrings strings, AppPalette p) async {
    setState(() => _isSyncingAll = true);
    final count = await _healthService.syncAllUnsyncedSessions();
    setState(() => _isSyncingAll = false);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${strings.sessionsSynced}: $count'),
          backgroundColor: p.recoveryGood,
        ),
      );
    }
  }
}
