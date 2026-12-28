import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/survey_state.dart';

/// Simple, field-practical BLE calibration screen:
/// - Per-Base 1-meter TxPower calibration (crucial when mixing Samsung/Xiaomi/iPhone!)
/// - Path Loss Exponent (n) for open field vs grassy/obstructed terrain
/// - Minimum RSSI cutoff threshold
class CalibrationScreen extends StatelessWidget {
  const CalibrationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SurveyState>();

    return Scaffold(
      backgroundColor: const Color(0xFF0F131D),
      appBar: AppBar(
        title: const Text('Kalibrasi Sinyal BLE'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Section 1: Per-Base 1-Meter TxPower Calibration
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF161C28),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Colors.tealAccent.withValues(alpha: 0.3),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.bluetooth_searching,
                          color: Colors.tealAccent, size: 20),
                      SizedBox(width: 8),
                      Text(
                        '1. Kalibrasi Daya Pancar (Jarak 1 Meter)',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Tiap merek HP punya kekuatan antena berbeda. Berdiri tepat 1 meter dari masing-masing Base, lalu tekan tombol Kalibrasi 1m agar konversi jarak meter lebih presisi.',
                    style: TextStyle(
                      color: Colors.white60,
                      fontSize: 11.5,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  ...state.anchors.map((anchor) {
                    final snap = state.liveSignals[anchor.id];
                    final txA = state.getAnchorTxPower(anchor.id);
                    final label = anchor.id.replaceAll('ANCHOR_', 'BASE ');

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111622),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF263045)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$label  (A = ${txA.toStringAsFixed(1)} dBm)',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  snap != null
                                      ? 'Live RSSI: ${snap.filteredRssi.toStringAsFixed(1)} dBm → ${snap.distanceMeters.toStringAsFixed(2)} m'
                                      : 'Sinyal belum tertangkap (buka Rover dulu)',
                                  style: TextStyle(
                                    color: snap != null
                                        ? Colors.tealAccent
                                        : Colors.white38,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: snap != null
                                  ? Colors.tealAccent
                                  : const Color(0xFF263045),
                              foregroundColor:
                                  snap != null ? Colors.black : Colors.white54,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                            ),
                            onPressed: snap == null
                                ? null
                                : () {
                                    final measured =
                                        state.calibrateAnchorAt1m(anchor.id);
                                    if (measured != null) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            '$label dikalibrasi 1m = ${measured.toStringAsFixed(1)} dBm',
                                          ),
                                          backgroundColor: Colors.teal,
                                        ),
                                      );
                                    }
                                  },
                            child: const Text(
                              'Set 1m',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Section 2: Environment Attenuation & RSSI Cutoff
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF161C28),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF2E384D)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.tune, color: Colors.tealAccent, size: 20),
                      SizedBox(width: 8),
                      Text(
                        '2. Parameter Lingkungan Lapangan',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Redaman Lingkungan (n):',
                        style: TextStyle(color: Colors.white70, fontSize: 12.5),
                      ),
                      Text(
                        state.pathLossExponent.toStringAsFixed(2),
                        style: const TextStyle(
                          color: Colors.tealAccent,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: state.pathLossExponent.clamp(1.8, 3.5),
                    min: 1.8,
                    max: 3.5,
                    divisions: 34,
                    activeColor: Colors.tealAccent,
                    onChanged: (v) =>
                        state.setBleCalibrationParams(pathLossExponent: v),
                  ),
                  const Text(
                    '2.0 = lapangan terbuka rata • 2.2–2.5 = taman/rumput • 2.8+ = banyak pohon/tembok',
                    style: TextStyle(color: Colors.white38, fontSize: 10.5),
                  ),
                  const Divider(color: Color(0xFF263045), height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Batas Minimal Sinyal (RSSI Cutoff):',
                        style: TextStyle(color: Colors.white70, fontSize: 12.5),
                      ),
                      Text(
                        '${state.bleMinRssiThreshold.toInt()} dBm',
                        style: const TextStyle(
                          color: Colors.tealAccent,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: state.bleMinRssiThreshold.clamp(-100.0, -70.0),
                    min: -100.0,
                    max: -70.0,
                    divisions: 30,
                    activeColor: Colors.tealAccent,
                    onChanged: (v) =>
                        state.setBleCalibrationParams(minRssiThreshold: v),
                  ),
                  const Text(
                    'Default -92 dBm (aman hingga ~15–20m). Naikkan ke -80 dBm jika ingin menolak sinyal jauh.',
                    style: TextStyle(color: Colors.white38, fontSize: 10.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
