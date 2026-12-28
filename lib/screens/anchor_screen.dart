import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/survey_state.dart';

class AnchorScreen extends StatefulWidget {
  const AnchorScreen({super.key});

  @override
  State<AnchorScreen> createState() => _AnchorScreenState();
}

class _AnchorScreenState extends State<AnchorScreen> {
  static const List<({String id, String label, String desc})> _roles = [
    (id: 'ANCHOR_A', label: 'BASE A', desc: 'Patok Awal (0, 0)'),
    (id: 'ANCHOR_B', label: 'BASE B', desc: 'Patok Sumbu X'),
    (id: 'ANCHOR_C', label: 'BASE C', desc: 'Patok Segitiga (4 HP)'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<SurveyState>().refreshHardwareStatus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SurveyState>();
    final isBroadcasting = state.isAdvertising;
    final hw = state.hardwareStatus;
    final selectedLabel = state.selectedAnchorId.replaceAll('ANCHOR_', 'BASE ');

    return Scaffold(
      backgroundColor: const Color(0xFF0F131D),
      appBar: AppBar(
        title: const Text('Mode Base / Patok (BLE Beacon)'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Live Broadcast Status Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF1A2130),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isBroadcasting
                      ? Colors.greenAccent
                      : Colors.orangeAccent.withValues(alpha: 0.45),
                  width: 1.8,
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    isBroadcasting ? Icons.podcasts : Icons.portable_wifi_off,
                    color: isBroadcasting
                        ? Colors.greenAccent
                        : Colors.orangeAccent,
                    size: 52,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isBroadcasting
                        ? '$selectedLabel SEDANG MEMANCAR BLE'
                        : '$selectedLabel BELUM MEMANCAR',
                    style: TextStyle(
                      color: isBroadcasting ? Colors.greenAccent : Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Kode Sesi: ${state.sessionCode} • ID Beacon: ${state.currentAnchorLocalName}',
                    style: const TextStyle(
                      color: Colors.tealAccent,
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'UUID: ${state.currentAnchorServiceUuid}',
                    style: const TextStyle(
                      color: Colors.white38,
                      fontFamily: 'monospace',
                      fontSize: 9.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF121722),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          state.isBarometerAvailable
                              ? Icons.speed
                              : Icons.info_outline,
                          color: state.isBarometerAvailable
                              ? Colors.tealAccent
                              : Colors.white54,
                          size: 14,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          state.isBarometerAvailable &&
                                  state.liveLocalPressureHpa != null
                              ? 'Barometer HP ini: ${state.liveLocalPressureHpa!.toStringAsFixed(2)} hPa'
                              : 'HP ini tidak memiliki sensor barometer (tetap bisa jadi Base!)',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Explicit Error / Permission Diagnostics Banner (never silent!)
            if (state.bleErrorMessage != null)
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.redAccent.withValues(alpha: 0.6),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.error_outline,
                            color: Colors.redAccent, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            state.bleErrorMessage!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (state.permissionPermanentlyDenied) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => state.openAppPermissionSettings(),
                          icon: const Icon(Icons.settings,
                              size: 16, color: Colors.tealAccent),
                          label: const Text(
                            'Buka Pengaturan HP',
                            style: TextStyle(color: Colors.tealAccent),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

            // Hardware support warning (if old Android chipset cannot advertise BLE)
            if (hw != null && !hw.supported && hw.bluetoothEnabled)
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.amberAccent.withValues(alpha: 0.5),
                  ),
                ),
                child: const Text(
                  'Perhatian: Chipset Bluetooth HP ini melaporkan tidak mendukung mode BLE Peripheral (Pemancar). Jika pancaran gagal, tukar peran HP ini menjadi ROVER saja.',
                  style: TextStyle(color: Colors.amberAccent, fontSize: 11.5),
                ),
              ),

            // Choose Anchor Identity (A, B, or C)
            const Text(
              '1. PILIH PATOK UNTUK HP INI:',
              style: TextStyle(
                color: Colors.tealAccent,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),

            Row(
              children: _roles.map((r) {
                final isSelected = state.selectedAnchorId == r.id;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4.0),
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: isSelected
                            ? Colors.orangeAccent.withValues(alpha: 0.2)
                            : const Color(0xFF161B26),
                        side: BorderSide(
                          color: isSelected
                              ? Colors.orangeAccent
                              : const Color(0xFF2E384D),
                          width: isSelected ? 2 : 1,
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: () => state.setSelectedAnchorId(r.id),
                      child: Column(
                        children: [
                          Text(
                            r.label,
                            style: TextStyle(
                              color: isSelected
                                  ? Colors.orangeAccent
                                  : Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            r.desc,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 9,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 20),

            // Start / Stop BLE Beacon Button
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    isBroadcasting ? Colors.redAccent : Colors.tealAccent,
                foregroundColor: isBroadcasting ? Colors.white : Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 18),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: Icon(
                isBroadcasting ? Icons.stop_circle : Icons.play_arrow,
                size: 26,
              ),
              label: Text(
                isBroadcasting
                    ? 'HENTIKAN PANCARAN BLE'
                    : 'MULAI PANCAR SINYAL $selectedLabel',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              onPressed: () async {
                if (isBroadcasting) {
                  await state.stopAnchorBeacon();
                } else {
                  await state.startAnchorBeacon();
                }
              },
            ),
            const SizedBox(height: 20),

            // Practical Field Tips Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF141822),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF2E384D)),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.tips_and_updates,
                          color: Colors.tealAccent, size: 18),
                      SizedBox(width: 8),
                      Text(
                        'Aturan Menaruh HP Base di Lapangan:',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 8),
                  Text(
                    '1. JANGAN taruh HP menempel langsung ke tanah (tanah menyerap sinyal BLE).\n'
                    '2. Letakkan di atas tripod, kursi, botol, atau patok setinggi ±0.5–1 meter.\n'
                    '3. HP Base WAJIB diam di tempat tersebut selama proses ukur berlangsung.\n'
                    '4. Biarkan layar aplikasi ini tetap terbuka (layar otomatis dijaga tidak mati saat memancar).\n'
                    '5. Tidak perlu Wi-Fi Hotspot atau pairing Bluetooth di Settings HP!',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 11.5,
                      height: 1.5,
                    ),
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
