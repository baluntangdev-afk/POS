import 'dart:io';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../data/backend_api/sources/reports_api.dart';

final exportProductVariantSalesCsvProvider = Provider<ExportProductVariantSalesCsv>((ref) {
  return ExportProductVariantSalesCsv(api: ref.watch(reportsApiProvider));
});

/// Downloads a CSV of sales by product variant (Ice / Hot / Cold, etc.) for a date range.
class ExportProductVariantSalesCsv {
  const ExportProductVariantSalesCsv({required ReportsApi api}) : _api = api;

  final ReportsApi _api;

  Future<String> call({DateTime? startDate, DateTime? endDate}) async {
    final now = DateTime.now();
    final start = startDate ?? DateTime(now.year, now.month, now.day);
    final end = endDate ?? DateTime(now.year, now.month, now.day, 23, 59, 59);

    final rows = await _api.getSalesByProductVariants(startDate: start, endDate: end);
    final money = NumberFormat('0.00');
    final buffer = StringBuffer();
    buffer.writeln('Product,Variant,Quantity,Total Sales,Share %');

    final total = rows.fold<double>(0, (sum, row) => sum + row.totalSales);
    for (final row in rows) {
      final pct = total > 0 ? row.totalSales / total * 100 : 0.0;
      buffer.writeln(
        '${_csv(row.productName)},${_csv(row.variantName)},'
        '${money.format(row.quantity)},${money.format(row.totalSales)},'
        '${pct.toStringAsFixed(1)}%',
      );
    }

    final startStr = _formatDate(start);
    final endStr = _formatDate(end);
    final suffix = startStr == endStr ? startStr : '${startStr}_to_$endStr';
    final filePath = _downloadsPath('sales_by_variant_$suffix.csv');
    await File(filePath).writeAsString(buffer.toString());
    return filePath;
  }

  String _downloadsPath(String fileName) {
    final userProfile = Platform.environment['USERPROFILE'] ?? '';
    final downloadsPath = '$userProfile\\Downloads';
    final savePath = Directory(downloadsPath).existsSync() ? downloadsPath : '.';
    return '$savePath\\$fileName';
  }

  String _csv(String value) {
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  String _formatDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}'
      '-${date.month.toString().padLeft(2, '0')}'
      '-${date.day.toString().padLeft(2, '0')}';
}
