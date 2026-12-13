import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/ble/polar_ble_manager.dart';
import '../../core/localization/app_strings.dart';
import '../../features/sedentary/sedentary_notifier.dart';
import '../../features/sleep/sleep_session_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/offline_sync_helper.dart';
import '../widgets/pulse_indicator.dart';

class DeviceScreen extends ConsumerStatefulWidget {
  const DeviceScreen({super.key});

  @override
  ConsumerState<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends ConsumerState<DeviceScreen> {
  bool _mockWalking = false;
  Future<bool>? _permissionsFuture;

  @override
  void initState() {
    super.initState();
    _permissionsFuture = PolarBleManager.hasBlePermissions();
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final p = AppTheme.of(context);
    final bleManager = ref.watch(polarBleManagerProvider);

    return Scaffold(
      appBar: AppBar(
        title: Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(strings.sensorTitle),
        ),
        actions: [
          StreamBuilder<int>(
            stream: bleManager.hrStream,
            initialData: bleManager.currentHr,
            builder: (context, snapshot) {
              final hr = snapshot.data ?? bleManager.currentHr;
              final isConnected = bleManager.connectionState == BleConnectionState.connected ||
                  bleManager.connectionState == BleConnectionState.streaming;

              return Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Center(
                  child: PulseIndicator(
                    hr: hr,
                    isConnected: isConnected,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: StreamBuilder<BleConnectionState>(
        stream: bleManager.stateStream,
        initialData: bleManager.connectionState,
        builder: (context, snapshot) {
          final state = snapshot.data ?? BleConnectionState.disconnected;
          final isConnected = state == BleConnectionState.connected ||
              state == BleConnectionState.streaming;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              // 0. Permission Banner
              FutureBuilder<bool>(
                future: _permissionsFuture,
                builder: (context, permSnapshot) {
                  if (permSnapshot.hasData && permSnapshot.data == false) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: p.recoveryModerate.withOpacity(p.isDark ? 0.14 : 0.10),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.security_rounded, color: p.recoveryModerate, size: 22),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              strings.bluetoothPermissionPrompt,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: p.recoveryModerate,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            onPressed: () async {
                              await PolarBleManager.requestBlePermissions();
                              setState(() {
                                _permissionsFuture = PolarBleManager.hasBlePermissions();
                              });
                            },
                            child: Text(strings.grantPermission, style: const TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    );
                  }
                  return const SizedBox.shrink();
                },
              ),

              // 1. Unified Hero Sensor Card (merges Connection + Paired info cleanly)
              _buildUnifiedSensorCard(bleManager, state, isConnected, strings, p),

              const SizedBox(height: 16),

              // 2. Discovered Devices List (shown immediately below when scanning)
              _buildDiscoveredDevicesList(bleManager, strings, p),

              // 3. Connected Telemetry Strip + Offline Flash Storage
              if (isConnected) ...[
                _buildLiveTelemetryCard(bleManager, strings, p),
                const SizedBox(height: 16),
                _buildOfflineStorageCard(bleManager, isConnected, strings, p),
                const SizedBox(height: 16),
              ],

              // 4. Collapsible Sensor Glossary (图注)
              _buildCollapsibleGlossary(strings, p),

              const SizedBox(height: 12),

              // 5. Collapsible Developer Hardware Simulator
              _buildCollapsibleSimulator(bleManager, strings, p),
            ],
          );
        },
      ),
    );
  }

  Widget _buildUnifiedSensorCard(
    PolarBleManager bleManager,
    BleConnectionState state,
    bool isConnected,
    AppStrings strings,
    AppPalette p,
  ) {
    final String statusText;
    switch (state) {
      case BleConnectionState.connected:
        statusText = strings.connected;
        break;
      case BleConnectionState.streaming:
        statusText = strings.streaming;
        break;
      case BleConnectionState.connecting:
        statusText = strings.connecting;
        break;
      case BleConnectionState.scanning:
        statusText = strings.scanning;
        break;
      case BleConnectionState.disconnected:
        statusText = strings.disconnected;
        break;
    }

    final deviceTitle = isConnected
        ? (bleManager.pairedDeviceName ?? bleManager.connectedDeviceId ?? 'Polar Verity Sense')
        : (bleManager.pairedDeviceName ?? strings.noDeviceConnected);

    final deviceId = isConnected ? bleManager.connectedDeviceId : bleManager.pairedDeviceId;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: (isConnected ? p.accent : p.textMuted)
                        .withOpacity(p.isDark ? 0.14 : 0.10),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(
                    isConnected ? Icons.bluetooth_connected_rounded : Icons.bluetooth_rounded,
                    color: isConnected ? p.accent : p.textMuted,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        deviceTitle,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: isConnected ? p.recoveryGood : p.textMuted,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              deviceId != null ? '$statusText · $deviceId' : statusText,
                              style: TextStyle(
                                fontSize: 12,
                                color: isConnected ? p.accent : p.textMuted,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (isConnected && bleManager.lastRssi != null)
                  _buildSignalBadge(bleManager.lastRssi!, strings, p),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (isConnected)
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.recoveryLow,
                        side: BorderSide(color: p.recoveryLow.withOpacity(0.5)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => bleManager.disconnect(),
                      child: Text(strings.disconnect, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  )
                else ...[
                  if (bleManager.pairedDeviceId != null) ...[
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: p.accent,
                          foregroundColor: p.onAccent,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: state == BleConnectionState.connecting
                            ? null
                            : () => bleManager.connectToDevice(bleManager.pairedDeviceId!),
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: Text(strings.reconnectNow, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: (bleManager.pairedDeviceId == null)
                        ? FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: p.accent,
                              foregroundColor: p.onAccent,
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            onPressed: state == BleConnectionState.scanning
                                ? null
                                : () => bleManager.searchForDevice(),
                            icon: state == BleConnectionState.scanning
                                ? SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: p.onAccent),
                                  )
                                : const Icon(Icons.search_rounded, size: 18),
                            label: Text(
                              state == BleConnectionState.scanning ? strings.scanningBtn : strings.scanBle,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                            ),
                          )
                        : OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: p.textPrimary,
                              side: BorderSide(color: p.hairline),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            onPressed: state == BleConnectionState.scanning
                                ? null
                                : () => bleManager.searchForDevice(),
                            icon: const Icon(Icons.search_rounded, size: 17),
                            label: Text(
                              state == BleConnectionState.scanning ? strings.scanningBtn : strings.scanBle,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                  ),
                ],
                if (bleManager.pairedDeviceId != null) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: strings.forgetDevice,
                    style: IconButton.styleFrom(
                      backgroundColor: p.surfaceAlt,
                      foregroundColor: p.textMuted,
                    ),
                    onPressed: () => bleManager.forgetDevice(),
                    icon: const Icon(Icons.link_off_rounded, size: 18),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSignalBadge(int rssi, AppStrings strings, AppPalette p) {
    final Color col;
    if (rssi >= -60) {
      col = p.recoveryGood;
    } else if (rssi >= -75) {
      col = p.accent;
    } else if (rssi >= -85) {
      col = p.recoveryModerate;
    } else {
      col = p.recoveryLow;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: col.withOpacity(p.isDark ? 0.14 : 0.10),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '$rssi dBm',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: col,
          fontFeatures: AppTheme.tabularFigures,
        ),
      ),
    );
  }

  Widget _buildLiveTelemetryCard(
    PolarBleManager bleManager,
    AppStrings strings,
    AppPalette p,
  ) {
    final isStreaming = bleManager.connectionState == BleConnectionState.streaming;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            // Battery
            Expanded(
              child: StreamBuilder<bool>(
                stream: bleManager.chargingStream,
                initialData: bleManager.isCharging,
                builder: (context, chargeSnap) {
                  final charging = chargeSnap.data ?? bleManager.isCharging;
                  return StreamBuilder<int>(
                    stream: bleManager.batteryStream,
                    initialData: bleManager.effectiveBatteryLevel,
                    builder: (context, snapshot) {
                      final battery = snapshot.data ?? bleManager.effectiveBatteryLevel;
                      final batText = battery != null
                          ? '$battery%${charging ? ' ⚡' : ''}'
                          : '--';
                      final col = battery != null && battery > 20 ? p.recoveryGood : p.recoveryLow;
                      return _buildInlineStat(
                        strings.sensorBattery,
                        batText,
                        col,
                        p,
                      );
                    },
                  );
                },
              ),
            ),
            Container(width: 1, height: 34, color: p.hairline),
            // Live HR
            Expanded(
              child: StreamBuilder<int>(
                stream: bleManager.hrStream,
                initialData: bleManager.currentHr,
                builder: (context, snapshot) {
                  final hr = snapshot.data ?? bleManager.currentHr ?? 0;
                  return _buildInlineStat(
                    strings.opticalHr,
                    hr > 0 ? '$hr' : '--',
                    p.heart,
                    p,
                    unit: hr > 0 ? strings.bpm : '',
                  );
                },
              ),
            ),
            Container(width: 1, height: 34, color: p.hairline),
            // ACC Stream
            Expanded(
              child: _buildInlineStat(
                'ACC / PPI',
                isStreaming ? '26/52Hz' : '--',
                isStreaming ? p.accent : p.textMuted,
                p,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInlineStat(
    String label,
    String value,
    Color accentColor,
    AppPalette p, {
    String unit = '',
  }) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: p.textMuted),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 5),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: accentColor,
                fontFeatures: AppTheme.tabularFigures,
              ),
            ),
            if (unit.isNotEmpty) ...[
              const SizedBox(width: 2),
              Text(unit, style: TextStyle(fontSize: 10, color: p.textMuted)),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildOfflineStorageCard(
    PolarBleManager bleManager,
    bool isConnected,
    AppStrings strings,
    AppPalette p,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.deviceMemory,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        strings.memoryDetail,
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                StreamBuilder<bool>(
                  stream: bleManager.offlineRecordingStream,
                  initialData: bleManager.isOfflineRecording,
                  builder: (context, snapshot) {
                    final isRecording = snapshot.data ?? bleManager.isOfflineRecording;
                    final col = isRecording ? p.recoveryGood : p.textMuted;
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: col.withOpacity(p.isDark ? 0.14 : 0.10),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(color: col, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            isRecording ? strings.recordingStatus : strings.offlineRecordingIdle,
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: col),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            StreamBuilder<bool>(
              stream: bleManager.offlineRecordingStream,
              initialData: bleManager.isOfflineRecording,
              builder: (context, snapshot) {
                final isRecording = snapshot.data ?? bleManager.isOfflineRecording;
                return Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: isRecording ? p.recoveryLow : p.recoveryGood,
                          side: BorderSide(
                            color: (isRecording ? p.recoveryLow : p.recoveryGood).withOpacity(0.55),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: isConnected
                            ? () async {
                                if (isRecording) {
                                  final ok = await bleManager.stopOfflineRecording();
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(ok ? strings.stopOfflineRecord : strings.syncStopFailed),
                                      ),
                                    );
                                  }
                                } else {
                                  final ok = await bleManager.startOfflineRecording();
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(ok ? strings.offlineRecordingActive : strings.syncStartFailed),
                                        backgroundColor: ok ? p.recoveryGood : p.recoveryLow,
                                      ),
                                    );
                                  }
                                }
                              }
                            : null,
                        icon: Icon(isRecording ? Icons.stop_rounded : Icons.fiber_manual_record_rounded, size: 15),
                        label: Text(
                          isRecording ? strings.stopOfflineRecord : strings.startOfflineRecord,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: p.accent,
                          foregroundColor: p.onAccent,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: isConnected
                            ? () => runOfflineSyncWithModal(
                                  context: context,
                                  ref: ref,
                                  strings: strings,
                                )
                            : null,
                        icon: const Icon(Icons.download_for_offline_outlined, size: 16),
                        label: Text(
                          strings.syncOfflineSleep,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDiscoveredDevicesList(
    PolarBleManager bleManager,
    AppStrings strings,
    AppPalette p,
  ) {
    return StreamBuilder<List<DiscoveredDevice>>(
      stream: bleManager.discoveredDevicesStream,
      initialData: const [],
      builder: (context, snapshot) {
        final devices = snapshot.data ?? [];
        if (devices.isEmpty) {
          return const SizedBox.shrink();
        }

        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.discoveredDevices,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.textPrimary),
                  ),
                  const SizedBox(height: 10),
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: devices.length,
                    separatorBuilder: (_, __) => const Divider(),
                    itemBuilder: (context, index) {
                      final dev = devices[index];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: p.surfaceAlt,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(Icons.watch_rounded, color: p.accent, size: 19),
                        ),
                        title: Text(
                          dev.name,
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: p.textPrimary),
                        ),
                        subtitle: Text(
                          '${strings.deviceIdLabel(dev.deviceId)} · ${strings.signalRssiLabel(dev.rssi)}',
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                        trailing: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: p.accent,
                            foregroundColor: p.onAccent,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: () =>
                              bleManager.connectToDevice(dev.deviceId, deviceName: dev.name),
                          child: Text(strings.connect, style: const TextStyle(fontSize: 12.5)),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCollapsibleGlossary(AppStrings strings, AppPalette p) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          leading: Icon(Icons.info_outline_rounded, color: p.accent, size: 19),
          title: Text(
            strings.deviceGlossaryTitle,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.textPrimary),
          ),
          iconColor: p.textMuted,
          collapsedIconColor: p.textMuted,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                strings.deviceGlossaryBody,
                style: TextStyle(fontSize: 12, color: p.textSecondary, height: 1.55),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCollapsibleSimulator(
    PolarBleManager bleManager,
    AppStrings strings,
    AppPalette p,
  ) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: bleManager.isMockMode,
          tilePadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          leading: Icon(Icons.science_outlined, color: p.rem, size: 19),
          title: Text(
            strings.hardwareSimulator,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.textPrimary),
          ),
          iconColor: p.textMuted,
          collapsedIconColor: p.textMuted,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    strings.hardwareSimulatorDesc,
                    style: TextStyle(fontSize: 12, color: p.textMuted, height: 1.4),
                  ),
                ),
                Switch(
                  value: bleManager.isMockMode,
                  activeColor: p.rem,
                  onChanged: (enable) {
                    setState(() {
                      bleManager.enableMockMode(enable);
                    });
                  },
                ),
              ],
            ),
            if (bleManager.isMockMode) ...[
              const Divider(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    strings.simulateWalking,
                    style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                  ),
                  FilterChip(
                    label: Text(_mockWalking ? strings.walking : strings.stationary),
                    selected: _mockWalking,
                    selectedColor: p.recoveryGood.withOpacity(0.22),
                    checkmarkColor: p.recoveryGood,
                    onSelected: (val) {
                      setState(() {
                        _mockWalking = val;
                        bleManager.setMockWalking(val);
                      });
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.rem,
                    side: BorderSide(color: p.rem.withOpacity(0.55)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () async {
                    final session = await ref
                        .read(sleepHistoryProvider.notifier)
                        .generateMockOfflineSleep();
                    if (context.mounted && session != null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(strings.offlineSyncSuccess),
                          backgroundColor: p.recoveryGood,
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.bedtime_rounded, size: 16),
                  label: Text(strings.generateMockOffline, style: const TextStyle(fontSize: 12)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
