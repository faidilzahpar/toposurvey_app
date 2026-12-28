import 'dart:math';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/survey_state.dart';
import '../widgets/topo_canvas.dart';

class MapContourScreen extends StatefulWidget {
  const MapContourScreen({super.key});

  @override
  State<MapContourScreen> createState() => _MapContourScreenState();
}

class _MapContourScreenState extends State<MapContourScreen> {
  double _contourInterval = 0.5;
  bool _showContourLines = true;
  bool _showPoints = true;
  bool _showPointLabels = true;

  final List<double> _availableIntervals = const [0.2, 0.5, 1.0, 2.0];

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SurveyState>();
    final points = state.surveyPoints;

    double? minZ;
    double? maxZ;
    if (points.isNotEmpty) {
      minZ = points.map((p) => p.z).reduce(min);
      maxZ = points.map((p) => p.z).reduce(max);
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0F131D),
      appBar: AppBar(
        title: const Text('Peta Topografi & Kontur'),
      ),
      body: Column(
        children: [
          // Top compact control strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: const Color(0xFF141923),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  const Text(
                    'Interval:',
                    style: TextStyle(color: Colors.white70, fontSize: 11.5),
                  ),
                  const SizedBox(width: 6),
                  ..._availableIntervals.map((val) {
                    final selected = _contourInterval == val;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text('${val}m'),
                        selected: selected,
                        selectedColor: Colors.tealAccent,
                        labelStyle: TextStyle(
                          color: selected ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                        backgroundColor: const Color(0xFF1E2638),
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) =>
                            setState(() => _contourInterval = val),
                      ),
                    );
                  }),
                  const SizedBox(width: 8),
                  FilterChip(
                    label: const Text('Kontur'),
                    selected: _showContourLines,
                    selectedColor: Colors.tealAccent,
                    labelStyle: TextStyle(
                      color: _showContourLines ? Colors.black : Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                    backgroundColor: const Color(0xFF1E2638),
                    visualDensity: VisualDensity.compact,
                    onSelected: (v) => setState(() => _showContourLines = v),
                  ),
                  const SizedBox(width: 6),
                  FilterChip(
                    label: const Text('Titik'),
                    selected: _showPoints,
                    selectedColor: Colors.tealAccent,
                    labelStyle: TextStyle(
                      color: _showPoints ? Colors.black : Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                    backgroundColor: const Color(0xFF1E2638),
                    visualDensity: VisualDensity.compact,
                    onSelected: (v) => setState(() => _showPoints = v),
                  ),
                  const SizedBox(width: 6),
                  FilterChip(
                    label: const Text('Label Z'),
                    selected: _showPointLabels,
                    selectedColor: Colors.tealAccent,
                    labelStyle: TextStyle(
                      color: _showPointLabels ? Colors.black : Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                    backgroundColor: const Color(0xFF1E2638),
                    visualDensity: VisualDensity.compact,
                    onSelected: (v) => setState(() => _showPointLabels = v),
                  ),
                ],
              ),
            ),
          ),

          // Interactive Zoomable Topo Canvas
          Expanded(
            child: InteractiveViewer(
              minScale: 0.5,
              maxScale: 5.0,
              child: SizedBox.expand(
                child: TopoCanvas(
                  anchors: state.anchors,
                  points: points,
                  liveRover: state.currentPositionResult,
                  liveDistances: state.liveDistances,
                  showContourLines: _showContourLines,
                  showPoints: _showPoints,
                  showPointLabels: _showPointLabels,
                  contourInterval: _contourInterval,
                ),
              ),
            ),
          ),

          // Bottom Elevation Legend & Summary
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            color: const Color(0xFF141923),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Total Titik: ${points.length}${points.length < 3 ? " (min. 3 titik utk garis kontur)" : ""}',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11.5,
                  ),
                ),
                Text(
                  minZ != null && maxZ != null
                      ? 'Z: ${minZ.toStringAsFixed(2)}m .. ${maxZ.toStringAsFixed(2)}m'
                      : 'Z: --',
                  style: const TextStyle(
                    color: Colors.tealAccent,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
