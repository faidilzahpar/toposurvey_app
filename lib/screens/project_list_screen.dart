import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../providers/survey_state.dart';
import '../services/export_service.dart';

class ProjectListScreen extends StatelessWidget {
  const ProjectListScreen({super.key});

  Future<void> _exportCsv(BuildContext context, SurveyState state) async {
    if (state.surveyPoints.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Belum ada titik survey yang terekam untuk diekspor.'),
          backgroundColor: Colors.orangeAccent,
        ),
      );
      return;
    }

    try {
      await ExportService.exportAndShareCsv(
        points: state.surveyPoints,
        anchors: state.anchors,
        projectName: state.projectName,
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mengekspor CSV: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  void _confirmClearAll(BuildContext context, SurveyState state) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1B2230),
        title: const Text(
          'Hapus Semua Titik?',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'Semua ${state.surveyPoints.length} titik hasil survei akan dihapus permanen dari HP ini.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () {
              state.clearPoints();
              Navigator.pop(ctx);
            },
            child: const Text('Hapus Semua',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SurveyState>();
    final points = state.surveyPoints;
    final timeFmt = DateFormat('HH:mm:ss');

    double? minZ;
    double? maxZ;
    if (points.isNotEmpty) {
      minZ = points.map((p) => p.z).reduce(min);
      maxZ = points.map((p) => p.z).reduce(max);
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0F131D),
      appBar: AppBar(
        title: Text('Data Titik (${points.length})'),
        actions: [
          if (points.isNotEmpty)
            IconButton(
              tooltip: 'Hapus Semua Titik',
              icon: const Icon(Icons.delete_sweep, color: Colors.redAccent),
              onPressed: () => _confirmClearAll(context, state),
            ),
        ],
      ),
      body: Column(
        children: [
          // Summary & Export CSV Header
          Container(
            margin: const EdgeInsets.all(14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF161C28),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF2E384D)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      state.projectName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      minZ != null && maxZ != null
                          ? 'ΔZ = ${(maxZ - minZ).toStringAsFixed(2)} m'
                          : 'Belum ada data',
                      style: const TextStyle(
                        color: Colors.tealAccent,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.tealAccent,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: const Icon(Icons.file_download),
                  label: const Text(
                    'EKSPOR & BAGIKAN DATA CSV (EXCEL)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  onPressed: () => _exportCsv(context, state),
                ),
              ],
            ),
          ),

          // Points List
          Expanded(
            child: points.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24.0),
                      child: Text(
                        'Belum ada titik permukaan yang direkam.\nBuka layar Rover dan tekan REKAM TITIK di lapangan.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54, fontSize: 13),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    itemCount: points.length,
                    itemBuilder: (context, idx) {
                      final p = points[points.length - 1 - idx];
                      return Card(
                        color: const Color(0xFF161C28),
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(color: Color(0xFF263045)),
                        ),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor:
                                Colors.tealAccent.withValues(alpha: 0.18),
                            child: Text(
                              '#${p.pointNumber}',
                              style: const TextStyle(
                                color: Colors.tealAccent,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          title: Text(
                            'X: ${p.x.toStringAsFixed(2)}m  •  Y: ${p.y.toStringAsFixed(2)}m  •  Z: ${p.z.toStringAsFixed(2)}m',
                            style: const TextStyle(
                              color: Colors.white,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.bold,
                              fontSize: 12.5,
                            ),
                          ),
                          subtitle: Text(
                            '[${p.code}]${p.note.isNotEmpty ? " ${p.note}" : ""} • Err ±${p.estimatedAccuracy.toStringAsFixed(2)}m • ${timeFmt.format(p.timestamp)}',
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 11,
                            ),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline,
                                color: Colors.redAccent, size: 20),
                            onPressed: () => state.deletePoint(p.id),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
