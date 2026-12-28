import 'dart:io';
import 'dart:math';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/survey_point.dart';
import '../models/anchor_node.dart';

/// Exports recorded survey points and base anchors to standard CSV (PNEZD)
/// that opens cleanly in Excel, Google Sheets, and GIS/CAD tools.
class ExportService {
  static String _formatCsvRow(List<dynamic> row) {
    return row.map((cell) {
      final s = cell.toString();
      if (s.contains(',') || s.contains('"') || s.contains('\n')) {
        return '"${s.replaceAll('"', '""')}"';
      }
      return s;
    }).join(',');
  }

  static String generateCsv({
    required List<SurveyPoint> points,
    required List<AnchorNode> anchors,
  }) {
    final rows = <List<dynamic>>[];

    rows.add([
      'PointID',
      'No',
      'X_Easting(m)',
      'Y_Northing(m)',
      'Z_Elevasi(m)',
      'DeltaZ_vs_BaseA(m)',
      'KodeFitur',
      'Catatan',
      'ErrorResidual(m)',
      'TekananBaro(hPa)',
      'Latitude',
      'Longitude',
      'Metode',
      'Waktu',
    ]);

    final baseA = anchors.firstWhere(
      (a) => a.id == 'ANCHOR_A',
      orElse: () => anchors.first,
    );
    final hasGlobalGps = baseA.latitude != null && baseA.longitude != null;
    final double? lat0 = baseA.latitude;
    final double? lon0 = baseA.longitude;

    const double metersPerLatDegree = 111319.49;
    final double metersPerLonDegree = hasGlobalGps
        ? metersPerLatDegree * cos(lat0! * (pi / 180.0))
        : metersPerLatDegree;

    for (final a in anchors) {
      double? aLat = a.latitude;
      double? aLon = a.longitude;
      if (hasGlobalGps && (aLat == null || aLon == null)) {
        aLat = lat0! + (a.y / metersPerLatDegree);
        aLon = lon0! + (a.x / metersPerLonDegree);
      }

      rows.add([
        a.id,
        0,
        a.x.toStringAsFixed(3),
        a.y.toStringAsFixed(3),
        a.z.toStringAsFixed(3),
        0.000,
        'BASE_PATOK',
        a.name,
        0.000,
        a.pressureHpa?.toStringAsFixed(2) ?? '',
        aLat?.toStringAsFixed(7) ?? '',
        aLon?.toStringAsFixed(7) ?? '',
        'PATOK_TETAP',
        a.lastSeen.toIso8601String(),
      ]);
    }

    final dateFormat = DateFormat('yyyy-MM-dd HH:mm:ss');
    for (final p in points) {
      double? pLat = p.latitude;
      double? pLon = p.longitude;
      if (hasGlobalGps && (pLat == null || pLon == null)) {
        pLat = lat0! + (p.y / metersPerLatDegree);
        pLon = lon0! + (p.x / metersPerLonDegree);
      }

      rows.add([
        p.id,
        p.pointNumber,
        p.x.toStringAsFixed(3),
        p.y.toStringAsFixed(3),
        p.z.toStringAsFixed(3),
        p.relativeElevation.toStringAsFixed(3),
        p.code,
        p.note,
        p.estimatedAccuracy.toStringAsFixed(3),
        p.pressureHpa?.toStringAsFixed(2) ?? '',
        pLat?.toStringAsFixed(7) ?? '',
        pLon?.toStringAsFixed(7) ?? '',
        p.calculationMethod,
        dateFormat.format(p.timestamp),
      ]);
    }

    return rows.map(_formatCsvRow).join('\r\n');
  }

  static Future<void> exportAndShareCsv({
    required List<SurveyPoint> points,
    required List<AnchorNode> anchors,
    required String projectName,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final sanitizedProject = projectName
        .trim()
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');
    final safeName = sanitizedProject.isEmpty ? 'TopoSurvey' : sanitizedProject;

    final content = generateCsv(points: points, anchors: anchors);
    final fileName = '${safeName}_$timestamp.csv';

    final file = File('${tempDir.path}/$fileName');
    await file.writeAsString(content);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: 'Data Survey Topografi: $fileName',
        text:
            'Hasil Survey Topografi CSV ($projectName) - Total ${points.length} titik ukur.',
      ),
    );
  }
}
