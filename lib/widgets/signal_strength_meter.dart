import 'package:flutter/material.dart';
import '../models/anchor_node.dart';
import '../services/ble_ranging_service.dart';

/// Displays live per-Base BLE detection status: RSSI (raw & Kalman),
/// estimated distance in meters, packet freshness, and remote barometer info.
class SignalStrengthMeter extends StatelessWidget {
  final List<AnchorNode> anchors;
  final Map<String, AnchorSignalSnapshot> liveSignals;
  final String sessionCode;

  const SignalStrengthMeter({
    super.key,
    required this.anchors,
    required this.liveSignals,
    required this.sessionCode,
  });

  @override
  Widget build(BuildContext context) {
    final activeCount =
        anchors.where((a) => liveSignals.containsKey(a.id)).length;
    final isReady = activeCount >= 2;

    String statusText;
    if (activeCount >= 3) {
      statusText = '$activeCount/${anchors.length} Base (Trilaterasi Penuh)';
    } else if (activeCount == 2) {
      statusText = '2/${anchors.length} Base (Bilaterasi 3 HP)';
    } else {
      statusText = '$activeCount/${anchors.length} Base Terdeteksi';
    }

    return Card(
      color: const Color(0xFF1A202E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.radar, color: Colors.tealAccent, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      'Radar Base BLE (Sesi $sessionCode)',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: isReady
                        ? Colors.green.withValues(alpha: 0.2)
                        : Colors.orange.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isReady
                          ? Colors.greenAccent.withValues(alpha: 0.5)
                          : Colors.orangeAccent.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    statusText,
                    style: TextStyle(
                      color:
                          isReady ? Colors.greenAccent : Colors.orangeAccent,
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ...anchors.map((anchor) {
              final snap = liveSignals[anchor.id];
              final isOnline = snap != null;

              Color dotColor = Colors.grey;
              if (isOnline) {
                if (snap.filteredRssi >= -72) {
                  dotColor = Colors.greenAccent;
                } else if (snap.filteredRssi >= -84) {
                  dotColor = Colors.amberAccent;
                } else {
                  dotColor = Colors.orangeAccent;
                }
              }

              final label = anchor.id.replaceAll('ANCHOR_', 'BASE ');

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF121722),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isOnline
                        ? dotColor.withValues(alpha: 0.35)
                        : const Color(0xFF263045),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: dotColor,
                        boxShadow: isOnline
                            ? [
                                BoxShadow(
                                  color: dotColor.withValues(alpha: 0.6),
                                  blurRadius: 6,
                                )
                              ]
                            : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                label,
                                style: TextStyle(
                                  color:
                                      isOnline ? Colors.white : Colors.white54,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12.5,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '(${anchor.x.toStringAsFixed(1)}, ${anchor.y.toStringAsFixed(1)}m)',
                                style: const TextStyle(
                                  color: Colors.white38,
                                  fontSize: 10.5,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          if (isOnline)
                            Text(
                              'RSSI: ${snap.filteredRssi.toStringAsFixed(1)} dBm (raw ${snap.rawRssi.toInt()}) • ${snap.ageSeconds.toStringAsFixed(1)} dtk lalu${snap.remotePressureHpa != null ? " • Baro ${snap.remotePressureHpa!.toStringAsFixed(1)} hPa" : ""}',
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 10,
                              ),
                              overflow: TextOverflow.ellipsis,
                            )
                          else
                            const Text(
                              'Belum terdeteksi — pastikan HP Base menyala & Sesi sama',
                              style: TextStyle(
                                color: Colors.white38,
                                fontSize: 10,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      isOnline
                          ? '${snap.distanceMeters.toStringAsFixed(2)} m'
                          : '-- m',
                      style: TextStyle(
                        color: isOnline ? dotColor : Colors.white30,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'monospace',
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
