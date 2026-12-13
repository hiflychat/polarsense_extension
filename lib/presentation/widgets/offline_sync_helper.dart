import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/ble/polar_ble_manager.dart';
import '../../core/localization/app_strings.dart';
import '../../features/sedentary/sedentary_notifier.dart';
import '../../features/sleep/sleep_session_controller.dart';
import '../theme/app_theme.dart';

/// Shared helper to run Verity Sense offline synchronization with a live progress bottom sheet
/// and structured error / diagnostic feedback.
Future<void> runOfflineSyncWithModal({
  required BuildContext context,
  required WidgetRef ref,
  required AppStrings strings,
}) async {
  final p = AppTheme.of(context);
  final bleManager = ref.read(polarBleManagerProvider);
  if (bleManager.connectionState == BleConnectionState.disconnected &&
      !bleManager.isMockMode) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(strings.pleaseConnectSenseFirst),
        backgroundColor: p.recoveryLow,
      ),
    );
    return;
  }

  String progressMessage = strings.preparingSyncChannel;
  StateSetter? modalSetState;

  showModalBottomSheet(
    context: context,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: p.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (context, setModalState) {
          modalSetState = setModalState;
          final mp = AppTheme.of(context);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 34,
                  height: 34,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.8,
                    color: mp.accent,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  strings.syncOfflineSleep,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: mp.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  progressMessage,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: mp.textSecondary),
                ),
              ],
            ),
          );
        },
      );
    },
  );

  final result =
      await ref.read(sleepHistoryProvider.notifier).syncOfflineSleepDetailed(
    strings: strings,
    onProgress: (status) {
      progressMessage = status;
      modalSetState?.call(() {});
    },
  );

  if (context.mounted) {
    Navigator.of(context, rootNavigator: true).pop();
  }

  if (!context.mounted) return;

  final session = result.session;
  if (session != null) {
    final prefix = result.syncedCount > 0
        ? strings.offlineSyncSuccess
        : strings.allExercisesAlreadySynced;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '$prefix (${session.formattedDuration(isZh: strings.isZh)}, ${strings.recoveryBadgeLabel}: ${session.recoveryScore})',
        ),
        backgroundColor: p.recoveryGood,
        duration: const Duration(seconds: 4),
      ),
    );
  } else {
    showOfflineSyncGuideOrErrorDialog(context, strings, result);
  }
}

void showOfflineSyncGuideOrErrorDialog(
  BuildContext context,
  AppStrings strings,
  OfflineSyncResult result,
) {
  final p = AppTheme.of(context);
  final isZh = strings.isZh;
  final rawErr = result.errorMessage ?? '';
  final isBusy = rawErr.contains('SYSTEM_BUSY') || rawErr.contains('202');

  String headline;
  if (isBusy) {
    headline = isZh
        ? '手环正忙或仍处于独立录制/游泳模式 (SYSTEM_BUSY 202)。请将手环切换回【蓝灯心率模式】或重启手环后重试。'
        : 'Sensor returned SYSTEM_BUSY (202). Please switch Verity Sense to Blue LED sensor mode or restart the sensor and retry.';
  } else if (rawErr.isNotEmpty) {
    headline = isZh
        ? '读取手环离线数据时遇到通信错误：\n$rawErr'
        : 'Communication error while reading offline data:\n$rawErr';
  } else if (result.entriesFound > 0 && result.skippedTooShort > 0) {
    headline = isZh
        ? '在手环中检测到 ${result.entriesFound} 条记录，但有效采样时长不足 30 秒（过短无法完成睡眠分期）。'
        : 'Found ${result.entriesFound} recording(s) on Sense, but fewer than 30 seconds of samples were recorded.';
  } else {
    headline = strings.noExercisesFound;
  }

  final diagText = _formatDiagnostics(result.diagnostics, strings);

  showDialog(
    context: context,
    builder: (ctx) {
      final dp = AppTheme.of(ctx);
      return AlertDialog(
        title: Row(
          children: [
            Icon(
              rawErr.isNotEmpty ? Icons.error_outline_rounded : Icons.info_outline_rounded,
              color: rawErr.isNotEmpty ? dp.recoveryLow : dp.accent,
              size: 22,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                strings.offlineGuideDialogTitle,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: dp.textPrimary,
                ),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                headline,
                style: TextStyle(
                  fontSize: 13,
                  color: rawErr.isNotEmpty ? dp.recoveryModerate : dp.textSecondary,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              _buildGuideStep(strings.offlineGuideStep1, dp),
              const SizedBox(height: 8),
              _buildGuideStep(strings.offlineGuideStep2, dp),
              const SizedBox(height: 8),
              _buildGuideStep(strings.offlineGuideStep3, dp),
              const SizedBox(height: 8),
              _buildGuideStep(strings.offlineGuideStep4, dp),
              if (diagText.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  isZh ? '设备存储诊断详情：' : 'Device Storage Diagnostics:',
                  style: TextStyle(
                    fontSize: 11,
                    color: dp.textMuted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: dp.surfaceAlt,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    diagText,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                      color: dp.textSecondary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(strings.ok, style: TextStyle(color: dp.accent)),
          ),
        ],
      );
    },
  );
}

String _formatDiagnostics(Map<String, dynamic>? diag, AppStrings strings) {
  if (diag == null || diag.isEmpty) return '';
  final isZh = strings.isZh;
  final buf = StringBuffer();
  if (diag['diskFreeBytes'] != null && diag['diskTotalBytes'] != null) {
    final freeMb = ((diag['diskFreeBytes'] as num) / (1024 * 1024)).toStringAsFixed(2);
    final totalMb = ((diag['diskTotalBytes'] as num) / (1024 * 1024)).toStringAsFixed(2);
    buf.writeln(isZh
        ? '存储空间: 可用 $freeMb MB / 共 $totalMb MB'
        : 'Disk: $freeMb MB free / $totalMb MB total');
  }
  buf.writeln(
    isZh
        ? '通道就绪: 文件传输=${diag['fileTransferReady']}, 离线录制=${diag['offlineRecordingReady']}'
        : 'Ready: fileTransfer=${diag['fileTransferReady']}, offlineRec=${diag['offlineRecordingReady']}',
  );
  final u0Paths = (diag['u0Paths'] as List?) ?? const [];
  buf.writeln(
    isZh
        ? '/U/0/ 目录条目 (${u0Paths.length}): ${u0Paths.take(12).join(', ')}'
        : '/U/0/ entries (${u0Paths.length}): ${u0Paths.take(12).join(', ')}',
  );
  final offlineEntries = (diag['offlineEntries'] as List?) ?? const [];
  if (offlineEntries.isNotEmpty) {
    buf.writeln(
      isZh
          ? '离线录制条目: ${offlineEntries.join(', ')}'
          : 'OfflineRec entries: ${offlineEntries.join(', ')}',
    );
  }
  final errors = (diag['errors'] as List?) ?? const [];
  if (errors.isNotEmpty) {
    buf.writeln(
      isZh
          ? '诊断日志: ${errors.join(' | ')}'
          : 'Errors: ${errors.join(' | ')}',
    );
  }
  return buf.toString().trim();
}

Widget _buildGuideStep(String step, AppPalette p) {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: p.surfaceAlt,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      step,
      style: TextStyle(fontSize: 12, color: p.textSecondary, height: 1.45),
    ),
  );
}
