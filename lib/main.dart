import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:spreadsheet_decoder/spreadsheet_decoder.dart';
import 'package:file_picker/file_picker.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';

void main() {
  runApp(const CinemaAnalyticsApp());
}

class CinemaAnalyticsApp extends StatelessWidget {
  const CinemaAnalyticsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cinema Analytics',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        primarySwatch: Colors.deepPurple,
        scaffoldBackgroundColor: const Color(0xFF1E1E2C),
        cardColor: const Color(0xFF2D2D44),
        useMaterial3: true,
      ),
      home: const AnalyticsScreen(),
    );
  }
}

/// Модель данных
class TicketData {
  final int id;
  final DateTime arrivalTime;
  final int serviceDurationSec;
  final String type;

  // Рассчитываемые поля
  late DateTime startTime;
  late DateTime endTime;
  late int waitTimeSec;
  late int queueSizeAtArrival;

  TicketData(this.id, this.arrivalTime, this.serviceDurationSec, this.type);
}

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  List<TicketData> reportData = [];
  bool isLoading = false;
  String? errorMessage;

  /// Главная функция загрузки (универсальная)
  Future<void> _pickAndProcessFile() async {
    setState(() {
      isLoading = true;
      errorMessage = null;
    });

    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
        withData: true,
      );

      if (result != null) {
        var bytes = result.files.single.bytes;

        // Резерв для Android/iOS (если bytes пустые)
        if (bytes == null && result.files.single.path != null) {
          bytes = File(result.files.single.path!).readAsBytesSync();
        }

        if (bytes == null) throw Exception("Файл пуст или недоступен.");

        // Декодируем
        var decoder = SpreadsheetDecoder.decodeBytes(bytes, update: true);

        if (decoder.tables.isEmpty) throw Exception("Excel файл не содержит страниц.");

        var tableKey = decoder.tables.keys.first;
        var table = decoder.tables[tableKey]!;

        List<TicketData> rawData = [];

        // Проходим по строкам (пропуская заголовок 0)
        for (int i = 1; i < table.rows.length; i++) {
          var row = table.rows[i];

          if (row.length < 2) continue;

          var valId = row[0];
          var valTime = row[1];
          var valDur = row.length > 2 ? row[2] : null;
          var valType = row.length > 3 ? row[3] : null;

          if (valId == null || valTime == null) continue;

          // 1. Парсинг ID
          int id = int.tryParse(valId.toString()) ?? 0;

          // 2. Парсинг Времени (Учитываем числовой формат Excel)
          DateTime? arrivalTime;

          if (valTime is num) {
            arrivalTime = _convertExcelDate(valTime.toDouble());
          } else if (valTime is DateTime) {
            arrivalTime = valTime;
          } else {
            String tStr = valTime.toString().replaceAll(" ", "T");
            arrivalTime = DateTime.tryParse(tStr);
          }

          if (arrivalTime == null) continue;

          // 3. Парсинг Длительности
          int duration = int.tryParse(valDur.toString()) ?? 60;

          // 4. Парсинг Типа
          String type = valType?.toString() ?? "Зритель";

          rawData.add(TicketData(id, arrivalTime, duration, type));
        }

        if (rawData.isEmpty) throw Exception("Не удалось распознать строки данных.");

        _calculateQueueMetrics(rawData);

      } else {
        setState(() => isLoading = false);
      }
    } catch (e) {
      setState(() {
        isLoading = false;
        errorMessage = "Ошибка: $e";
      });
    }
  }

  /// Конвертер даты Excel
  DateTime _convertExcelDate(double serial) {
    final baseDate = DateTime(1899, 12, 30);
    int days = serial.floor();
    double timePart = serial - days;
    DateTime date = baseDate.add(Duration(days: days));
    int millis = (timePart * 24 * 60 * 60 * 1000).round();
    return date.add(Duration(milliseconds: millis));
  }

  /// Расчет очереди
  void _calculateQueueMetrics(List<TicketData> rawData) {
    rawData.sort((a, b) => a.arrivalTime.compareTo(b.arrivalTime));
    DateTime lastEndTime = rawData.first.arrivalTime;

    for (int i = 0; i < rawData.length; i++) {
      var ticket = rawData[i];

      if (ticket.arrivalTime.isAfter(lastEndTime)) {
        ticket.startTime = ticket.arrivalTime;
      } else {
        ticket.startTime = lastEndTime;
      }

      ticket.waitTimeSec = ticket.startTime.difference(ticket.arrivalTime).inSeconds;
      ticket.endTime = ticket.startTime.add(Duration(seconds: ticket.serviceDurationSec));
      lastEndTime = ticket.endTime;

      int queueCount = 0;
      for (int j = i - 1; j >= 0; j--) {
        if (rawData[j].endTime.isAfter(ticket.arrivalTime)) {
          queueCount++;
        } else {
          break;
        }
      }
      ticket.queueSizeAtArrival = queueCount;
    }

    setState(() {
      reportData = rawData;
      isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    // Экран загрузки
    if (reportData.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text("Анализ данных")),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (errorMessage != null)
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Text(errorMessage!, style: const TextStyle(color: Colors.red), textAlign: TextAlign.center),
                ),
              Icon(Icons.analytics_outlined, size: 80, color: Colors.deepPurpleAccent.withOpacity(0.5)),
              const SizedBox(height: 20),
              const Text("Нет данных для отображения", style: TextStyle(fontSize: 16, color: Colors.grey)),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: _pickAndProcessFile,
                icon: const Icon(Icons.folder_open),
                label: const Text("Загрузить Excel файл"),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                ),
              )
            ],
          ),
        ),
      );
    }

    // Расчет общих показателей
    int total = reportData.length;
    int maxQueue = reportData.map((e) => e.queueSizeAtArrival).reduce(max);
    double avgWait = reportData.map((e) => e.waitTimeSec).reduce((a, b) => a + b) / total;

    return Scaffold(
      appBar: AppBar(
        title: const Text("Отчет по работе кассы"),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => reportData.clear()),
            tooltip: "Сбросить",
          )
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          // 1. Статус системы
          _buildStatusHeader(maxQueue),
          const SizedBox(height: 20),

          // 2. Основные цифры
          _buildMetricsGrid(total, maxQueue, avgWait),
          const SizedBox(height: 30),

          // 3. График
          const Text("График роста очереди:", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 15),
          _buildChart(),
          const SizedBox(height: 30),

          // 4. Список (Таблица)
          const Text("Детализация по клиентам (выборочно):", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          _buildDataTable(),

          // Место под 12-й пункт было тут, теперь его нет.
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  // --- Виджеты интерфейса ---

  Widget _buildStatusHeader(int maxQueue) {
    Color color;
    String text;
    String subtext;
    IconData icon;

    if (maxQueue < 5) {
      color = Colors.green;
      text = "ОТЛИЧНО";
      subtext = "Очередей нет, касса справляется.";
      icon = Icons.check_circle_outline;
    } else if (maxQueue < 20) {
      color = Colors.orange;
      text = "НАГРУЗКА";
      subtext = "Есть небольшие задержки.";
      icon = Icons.warning_amber_rounded;
    } else {
      color = Colors.redAccent;
      text = "ПЕРЕГРУЗКА";
      subtext = "Критические задержки обслуживания!";
      icon = Icons.error_outline;
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
          color: color.withOpacity(0.15),
          border: Border.all(color: color.withOpacity(0.5)),
          borderRadius: BorderRadius.circular(16)
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 40),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("Состояние системы", style: TextStyle(color: color.withOpacity(0.8), fontSize: 12)),
                  Text(text, style: TextStyle(color: color, fontSize: 24, fontWeight: FontWeight.bold, letterSpacing: 1.2)),
                  Text(subtext, style: const TextStyle(color: Colors.white70, fontSize: 14)),
                ]
            ),
          )
        ],
      ),
    );
  }

  Widget _buildMetricsGrid(int total, int max, double avg) {
    return Row(
      children: [
        Expanded(child: _metricCard("Всего клиентов", "$total", Icons.people)),
        const SizedBox(width: 12),
        Expanded(child: _metricCard("Макс. очередь", "$max чел.", Icons.groups)),
        const SizedBox(width: 12),
        Expanded(child: _metricCard("Ср. ожидание", "${(avg/60).toStringAsFixed(1)} секунд", Icons.timer)),
      ],
    );
  }

  Widget _metricCard(String title, String val, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
      decoration: BoxDecoration(
          color: const Color(0xFF2D2D44),
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 4, offset: const Offset(0, 2))
          ]
      ),
      child: Column(
        children: [
          Icon(icon, color: Colors.deepPurpleAccent, size: 24),
          const SizedBox(height: 8),
          Text(val, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)),
          const SizedBox(height: 4),
          Text(title, style: const TextStyle(fontSize: 12, color: Colors.grey), textAlign: TextAlign.center),
        ],
      ),
    );
  }

  Widget _buildChart() {
    // Оптимизация: берем каждую 20-ю точку для гладкости
    int step = max(1, (reportData.length / 50).floor());
    List<FlSpot> spots = [];
    for (int i = 0; i < reportData.length; i += step) {
      spots.add(FlSpot(i.toDouble(), reportData[i].queueSizeAtArrival.toDouble()));
    }

    return Container(
      height: 220,
      padding: const EdgeInsets.only(right: 16, top: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF232333),
        borderRadius: BorderRadius.circular(12),
      ),
      child: LineChart(LineChartData(
        lineBarsData: [LineChartBarData(
            spots: spots,
            isCurved: true,
            color: Colors.deepPurpleAccent,
            barWidth: 3,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(show: true, color: Colors.deepPurpleAccent.withOpacity(0.2))
        )],
        titlesData: FlTitlesData(
          show: true,
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                getTitlesWidget: (val, meta) => const Text(""), // Скрываем подписи снизу для чистоты
              )
          ),
        ),
        gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (val) => FlLine(color: Colors.white10, strokeWidth: 1)
        ),
        borderData: FlBorderData(show: false),
      )),
    );
  }

  Widget _buildDataTable() {
    // Показываем: начало, середина (если есть) и конец очереди
    List<TicketData> list = [];
    if (reportData.length > 10) {
      list.addAll(reportData.take(3)); // Первые 3
      list.addAll(reportData.skip(reportData.length ~/ 2 - 2).take(3)); // Середина
      list.addAll(reportData.skip(reportData.length - 4)); // Последние 4
    } else {
      list = reportData;
    }

    return Card(
      color: const Color(0xFF2D2D44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Column(
        children: list.map((t) {
          bool isWaitLong = t.waitTimeSec > 600; // > 10 минут

          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
            leading: Container(
              width: 40, height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: isWaitLong ? Colors.red.withOpacity(0.2) : Colors.green.withOpacity(0.2),
                  shape: BoxShape.circle,
                  border: Border.all(color: isWaitLong ? Colors.red : Colors.green)
              ),
              child: Text("${t.id}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
            ),
            title: Text(t.type, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            subtitle: Text("Пришел: ${DateFormat('HH:mm').format(t.arrivalTime)}", style: TextStyle(fontSize: 12, color: Colors.grey[400])),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text("Ждал:", style: TextStyle(fontSize: 10, color: Colors.grey[500])),
                Text(
                    "${(t.waitTimeSec / 60).toStringAsFixed(1)} секунд",
                    style: TextStyle(
                        color: isWaitLong ? Colors.redAccent : Colors.greenAccent,
                        fontWeight: FontWeight.bold,
                        fontSize: 14
                    )
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}