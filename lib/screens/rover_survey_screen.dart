import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/survey_state.dart';
import '../services/multilateration_engine.dart';
import '../widgets/signal_strength_meter.dart';
import '../widgets/topo_canvas.dart';
import 'calibration_screen.dart';
import 'map_contour_screen.dart';

class RoverSurveyScreen extends StatefulWidget {
  const RoverSurveyScreen({super.key});

  @override
  State<RoverSurveyScreen> createState() => _RoverSurveyScreenState();
}

class _RoverSurveyScreenState extends State<RoverSurveyScreen> {
  String _selectedCode = 'KONTUR';
  final TextEditingController _noteController = TextEditingController();

  final List<String> _codes = const [
    'KONTUR',
    'TINGGI',
    'RENDAH',
    'PARIT',
    'BATAS',
    'JALAN',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = context.read<SurveyState>();
      if (!state.isScanning) {
        state.startRoverSurvey();
      }
    });
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  void _openTapeMeasureDialog(BuildContext context, SurveyState state) {
    bool useThree = state.useThreeBases;
    final abCtrl = TextEditingController(text: state.distAB.toStringAsFixed(1));
    final acCtrl = TextEditingController(text: state.distAC.toStringAsFixed(1));
    final bcCtrl = TextEditingController(text: state.distBC.toStringAsFixed(1));
    final zCtrl = TextEditingController(text: state.baseAZ.toStringAsFixed(1));
    String? errorMsg;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF161C28),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final dAB = double.tryParse(abCtrl.text.replaceAll(',', '.')) ?? 0;
          final dAC = double.tryParse(acCtrl.text.replaceAll(',', '.')) ?? 0;
          final dBC = double.tryParse(bcCtrl.text.replaceAll(',', '.')) ?? 0;
          final previewC = useThree
              ? MultilaterationEngine.computeTriangleAnchorC(
                  dAB: dAB,
                  dAC: dAC,
                  dBC: dBC,
                )
              : null;

          return Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 18,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.straighten, color: Colors.tealAccent),
                      SizedBox(width: 8),
                      Text(
                        'Atur Jarak Patok (Hasil Meteran)',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Ukur jarak antar HP Base pakai meteran gulung. Tidak harus 10m — masukkan angka asli lapangan (ideal 5–15m).',
                    style: TextStyle(color: Colors.white60, fontSize: 11.5),
                  ),
                  const SizedBox(height: 14),

                  // 3 HP vs 4 HP Selector
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('4 HP (3 Base Segitiga)'),
                          selected: useThree,
                          selectedColor: Colors.tealAccent,
                          labelStyle: TextStyle(
                            color: useThree ? Colors.black : Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 11.5,
                          ),
                          onSelected: (_) =>
                              setModalState(() => useThree = true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('3 HP (2 Base A–B)'),
                          selected: !useThree,
                          selectedColor: Colors.tealAccent,
                          labelStyle: TextStyle(
                            color: !useThree ? Colors.black : Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 11.5,
                          ),
                          onSelected: (_) =>
                              setModalState(() => useThree = false),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  TextField(
                    controller: abCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Jarak Base A ke Base B (meter)',
                      labelStyle: TextStyle(color: Colors.white70),
                      filled: true,
                      fillColor: Color(0xFF101520),
                    ),
                    onChanged: (_) => setModalState(() => errorMsg = null),
                  ),

                  if (useThree) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: acCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            style: const TextStyle(color: Colors.white),
                            decoration: const InputDecoration(
                              labelText: 'Jarak A ke C (m)',
                              labelStyle: TextStyle(color: Colors.white70),
                              filled: true,
                              fillColor: Color(0xFF101520),
                            ),
                            onChanged: (_) =>
                                setModalState(() => errorMsg = null),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: bcCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            style: const TextStyle(color: Colors.white),
                            decoration: const InputDecoration(
                              labelText: 'Jarak B ke C (m)',
                              labelStyle: TextStyle(color: Colors.white70),
                              filled: true,
                              fillColor: Color(0xFF101520),
                            ),
                            onChanged: (_) =>
                                setModalState(() => errorMsg = null),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      previewC != null
                          ? 'Koordinat Base C otomatis: X = ${previewC.x.toStringAsFixed(2)} m, Y = ${previewC.y.toStringAsFixed(2)} m'
                          : 'Masukkan 3 sisi segitiga yang valid (jangan sejajar garis lurus).',
                      style: TextStyle(
                        color: previewC != null
                            ? Colors.tealAccent
                            : Colors.orangeAccent,
                        fontSize: 11.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],

                  const SizedBox(height: 10),
                  TextField(
                    controller: zCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Ketinggian Acuan Base A / Z0 (meter)',
                      helperText: 'Biarkan 0.0 m untuk elevasi relatif terhadap Patok A',
                      helperStyle: TextStyle(color: Colors.white38, fontSize: 10.5),
                      labelStyle: TextStyle(color: Colors.white70),
                      filled: true,
                      fillColor: Color(0xFF101520),
                    ),
                  ),

                  if (errorMsg != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      errorMsg!,
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),

                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.tealAccent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(Icons.check),
                    label: const Text(
                      'TERAPKAN JARAK PATOK',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onPressed: () {
                      final err = state.applyTapeMeasureGeometry(
                        useThreeBases: useThree,
                        dAB: double.tryParse(abCtrl.text.replaceAll(',', '.')) ??
                            0,
                        dAC: double.tryParse(acCtrl.text.replaceAll(',', '.')),
                        dBC: double.tryParse(bcCtrl.text.replaceAll(',', '.')),
                        baseAZ:
                            double.tryParse(zCtrl.text.replaceAll(',', '.')) ??
                                0.0,
                      );
                      if (err != null) {
                        setModalState(() => errorMsg = err);
                      } else {
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Geometri Patok Base diperbarui!'),
                            backgroundColor: Colors.teal,
                          ),
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _recordPoint(SurveyState state) {
    if (state.currentPositionResult == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Belum ada fix trilaterasi! Pastikan minimal 2 HP Base sedang memancar BLE dengan Kode Sesi yang sama.',
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final point = state.recordCurrentPoint(
      code: _selectedCode,
      note: _noteController.text.trim(),
    );

    if (point != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Titik #${point.pointNumber} [$_selectedCode] (${point.x.toStringAsFixed(2)}, ${point.y.toStringAsFixed(2)}, Z=${point.z.toStringAsFixed(2)}m) tersimpan!',
          ),
          backgroundColor: Colors.teal,
          duration: const Duration(seconds: 1),
        ),
      );
      _noteController.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SurveyState>();
    final pos = state.currentPositionResult;
    final filterStats = state.bleFilterStats;

    return Scaffold(
      backgroundColor: const Color(0xFF0F131D),
      appBar: AppBar(
        title: const Text('Survey Rover (Alat Ukur)'),
        actions: [
          IconButton(
            tooltip: 'Atur Jarak Meteran Patok Base',
            icon: const Icon(Icons.straighten, color: Colors.orangeAccent),
            onPressed: () => _openTapeMeasureDialog(context, state),
          ),
          IconButton(
            tooltip: 'Kalibrasi BLE 1m',
            icon: const Icon(Icons.tune, color: Colors.tealAccent),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CalibrationScreen()),
              );
            },
          ),
          IconButton(
            tooltip: 'Peta Kontur Layar Penuh',
            icon: const Icon(Icons.fullscreen, color: Colors.tealAccent),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MapContourScreen()),
              );
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Explicit BLE / Permission Error Banner
            if (state.bleErrorMessage != null || !state.isScanning)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.redAccent.withValues(alpha: 0.55),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.bluetooth_disabled,
                            color: Colors.redAccent, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            state.bleErrorMessage ??
                                'Scanner BLE belum aktif. Tekan Mulai Scan di bawah.',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (state.permissionPermanentlyDenied)
                          TextButton(
                            onPressed: () => state.openAppPermissionSettings(),
                            child: const Text(
                              'Pengaturan HP',
                              style: TextStyle(color: Colors.orangeAccent),
                            ),
                          ),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.tealAccent,
                            foregroundColor: Colors.black,
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(Icons.refresh, size: 16),
                          label: const Text(
                            'Izinkan & Scan BLE',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                          onPressed: () => state.startRoverSurvey(),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

            // Live 3D Coordinates Card (Z, X, Y)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF161C28),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: pos != null && pos.isAccurate
                      ? Colors.tealAccent
                      : Colors.orangeAccent,
                  width: 1.5,
                ),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.landscape,
                              color: Colors.tealAccent, size: 18),
                          SizedBox(width: 6),
                          Text(
                            'KETINGGIAN (Z):',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: pos != null
                              ? Colors.green.withValues(alpha: 0.2)
                              : Colors.orange.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          pos != null
                              ? '${pos.activeAnchorCount} Base • Err ±${pos.residualError.toStringAsFixed(2)}m'
                              : 'Menunggu min. 2 Base...',
                          style: TextStyle(
                            color: pos != null
                                ? Colors.greenAccent
                                : Colors.orangeAccent,
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    pos != null ? '${pos.z.toStringAsFixed(2)} m' : '--.-- m',
                    style: const TextStyle(
                      color: Colors.tealAccent,
                      fontSize: 38,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'monospace',
                    ),
                  ),
                  Text(
                    'Sumber Z: ${state.elevationSourceLabel}',
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Quick Action: Zero Elevation at Base A + Edit Tape Distance
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.tealAccent,
                          side: BorderSide(
                            color: Colors.tealAccent.withValues(alpha: 0.5),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.vertical_align_bottom, size: 15),
                        label: const Text(
                          'Set Nol Z di Patok A',
                          style: TextStyle(fontSize: 11),
                        ),
                        onPressed: () {
                          final ok = state.calibrateZeroElevationAtBaseA();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                ok
                                    ? 'Elevasi nol dikalibrasi di posisi ini (Z = ${state.baseAZ.toStringAsFixed(1)} m).'
                                    : 'Sensor barometer / GPS belum terbaca.',
                              ),
                              backgroundColor:
                                  ok ? Colors.teal : Colors.orangeAccent,
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.orangeAccent,
                          side: BorderSide(
                            color: Colors.orangeAccent.withValues(alpha: 0.5),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.straighten, size: 15),
                        label: const Text(
                          'Jarak Patok',
                          style: TextStyle(fontSize: 11),
                        ),
                        onPressed: () =>
                            _openTapeMeasureDialog(context, state),
                      ),
                    ],
                  ),

                  const Divider(color: Color(0xFF2E384D), height: 22),

                  // Horizontal Coordinates (X, Y)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Column(
                        children: [
                          const Text(
                            'EASTING (X)',
                            style: TextStyle(
                              color: Colors.white60,
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            pos != null
                                ? '${pos.x.toStringAsFixed(2)} m'
                                : '-- m',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                      Container(
                        height: 28,
                        width: 1,
                        color: const Color(0xFF2E384D),
                      ),
                      Column(
                        children: [
                          const Text(
                            'NORTHING (Y)',
                            style: TextStyle(
                              color: Colors.white60,
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            pos != null
                                ? '${pos.y.toStringAsFixed(2)} m'
                                : '-- m',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),

                  // Side toggle (only shown when exactly 2 bases are active — Bilateration 3 HP)
                  if (pos != null && pos.activeAnchorCount == 2) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF121722),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.tealAccent.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Sisi Garis A–B: ${state.surveySidePositive ? "Depan (+Y)" : "Belakang (-Y)"}',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                            ),
                          ),
                          InkWell(
                            onTap: () => state.toggleSurveySide(),
                            child: const Row(
                              children: [
                                Icon(Icons.swap_horiz,
                                    color: Colors.tealAccent, size: 15),
                                SizedBox(width: 4),
                                Text(
                                  'Tukar',
                                  style: TextStyle(
                                    color: Colors.tealAccent,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Anti-Foreign Device Filter Diagnostics Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF121620),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF232D3F)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.shield, color: Colors.tealAccent, size: 14),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Filter Sesi ${state.sessionCode}: ${filterStats.validPacketsCount} paket valid • ${filterStats.droppedForeignCount} HP asing & ${filterStats.droppedWeakRssiCount} sinyal lemah dibuang',
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 10,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Feature Code Chips + Optional Note + Big Record Button
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: _codes.map((code) {
                final isSelected = _selectedCode == code;
                return ChoiceChip(
                  label: Text(code),
                  selected: isSelected,
                  selectedColor: Colors.tealAccent,
                  labelStyle: TextStyle(
                    color: isSelected ? Colors.black : Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 11.5,
                  ),
                  backgroundColor: const Color(0xFF1B2230),
                  onSelected: (selected) {
                    if (selected) setState(() => _selectedCode = code);
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteController,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Catatan titik (opsional, misal: gundukan tengah)',
                hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
                filled: true,
                fillColor: const Color(0xFF161C28),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0xFF2E384D)),
                ),
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.tealAccent,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.add_location_alt, size: 26),
              label: Text(
                'REKAM TITIK #${state.surveyPoints.length + 1} [$_selectedCode]',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              onPressed: () => _recordPoint(state),
            ),
            const SizedBox(height: 16),

            // Live BLE Radar for Base A, B, (C)
            SignalStrengthMeter(
              anchors: state.anchors,
              liveSignals: state.liveSignals,
              sessionCode: state.sessionCode,
            ),
            const SizedBox(height: 14),

            // Mini Topo Contour Preview
            Container(
              height: 210,
              decoration: BoxDecoration(
                color: const Color(0xFF131722),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF2E384D)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: TopoCanvas(
                  anchors: state.anchors,
                  points: state.surveyPoints,
                  liveRover: state.currentPositionResult,
                  liveDistances: state.liveDistances,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
