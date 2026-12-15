import 'dart:isolate';

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';

import '../../../data/backend_api/schemas/pos_terminal_dto.dart';
import '../../../gen/assets.gen.dart';
import '../../../utils/printer_text_sanitizer.dart';
import '../entities/z_reading.dart';

final encodeEscPosZReadingMenuSampleProvider = Provider<EncodeEscPosZReadingMenuSample>((ref) {
  return EncodeEscPosZReadingMenuSample();
});

/// ESC/POS slip for the non-official 40% menu sample preview.
/// Intentionally labeled so it cannot be mistaken for a closed Z-Reading.
class EncodeEscPosZReadingMenuSample {
  static final _moneyFormat = NumberFormat('#,##0.00');

  Future<Uint8List> call({
    required ZReadingMenuSamplePreview preview,
    required PosTerminalDto terminal,
  }) async {
    final profile = await CapabilityProfile.load();
    final logoData = await rootBundle.load(Assets.images.cartivoLogo.path);
    final logoBytes = logoData.buffer.asUint8List();

    return Isolate.run(() async {
      var bytes = <int>[];
      final generator = Generator(PaperSize.mm80, profile);

      final logo = img.decodeImage(logoBytes);
      if (logo != null) {
        final resized = img.copyResize(logo, width: 380);
        final grayscale = img.grayscale(resized);
        bytes += generator.image(grayscale);
      }
      bytes += generator.reset();
      bytes += generator.feed(1);

      bytes += generator.text(
        sanitizeForPrinter(
          (terminal.legalName?.trim().isNotEmpty ?? false)
              ? terminal.legalName!.trim()
              : 'POS Terminal',
        ),
        styles: const PosStyles(align: PosAlign.center),
      );
      bytes += generator.text(
        sanitizeForPrinter(terminal.address.trim()),
        styles: const PosStyles(align: PosAlign.center),
      );
      bytes += generator.text(
        'TIN: ${sanitizeForPrinter(terminal.tinNumber)}',
        styles: const PosStyles(align: PosAlign.center),
      );
      bytes += generator.feed(1);

      bytes += generator.text(
        'MENU SAMPLE PREVIEW',
        styles: const PosStyles(align: PosAlign.center, bold: true),
      );
      bytes += generator.text(
        'NON-OFFICIAL - NOT FOR CLOSING',
        styles: const PosStyles(align: PosAlign.center, bold: true),
      );
      bytes += generator.text(
        '${preview.includedPercentage}% RANDOM MENU ORDERS',
        styles: const PosStyles(align: PosAlign.center),
      );
      bytes += generator.feed(1);

      bytes += _divider(generator);
      bytes += generator.text(
        'Period: ${_periodLabel(preview.periodStart, preview.periodEnd)}',
      );
      bytes += generator.text(
        'Generated: ${sanitizeForPrinter(DateFormat.yMd().add_jm().format(preview.reportGeneratedAt.toLocal()))}',
      );
      bytes += generator.text(
        'Selected: ${preview.includedOrderCount} of ${preview.sourceOrderCount} orders',
      );
      bytes += _divider(generator);

      bytes += _sectionHeader(generator, 'GRAND TOTAL');
      bytes += _amountRow(generator, 'Beginning Balance', preview.beginningBalance);
      bytes += _amountRow(generator, 'Ending Balance', preview.endingBalance, bold: true);
      bytes += _divider(generator);

      bytes += _sectionHeader(generator, 'SALES SUMMARY');
      for (final row in preview.salesByPaymentMethod) {
        bytes += _amountRow(generator, row.name, row.amount);
      }
      bytes += _amountRow(generator, 'Total Sales', preview.totalSales, bold: true);
      bytes += _divider(generator);

      bytes += _sectionHeader(generator, 'SALES BY CATEGORY');
      for (final row in preview.salesByCategory) {
        bytes += _amountRow(generator, '${row.name} [${row.quantity}]', row.amount);
      }
      bytes += _divider(generator);

      bytes += _sectionHeader(generator, 'TRANSACTION SUMMARY');
      bytes += _countRow(generator, 'Total', preview.totalTransactions);
      bytes += _countRow(generator, 'Completed', preview.completedTransactions);
      bytes += _countRow(generator, 'Voided', preview.voidedTransactions);
      bytes += _countRow(generator, 'Refunded', preview.refundedTransactions);
      bytes += _divider(generator);

      bytes += _sectionHeader(generator, 'DISCOUNT SUMMARY');
      for (final row in preview.discounts) {
        bytes += _amountRow(generator, row.name, row.amount);
      }
      bytes += _amountRow(generator, 'Total Discounts', preview.totalDiscounts, bold: true);
      bytes += _divider(generator);

      bytes += _sectionHeader(generator, 'TAX SUMMARY');
      bytes += _amountRow(generator, 'VAT Sales', preview.vatSales);
      bytes += _amountRow(generator, 'VAT Amount', preview.vatAmount);
      bytes += _amountRow(generator, 'VAT-Exempt Sales', preview.vatExemptSales);
      bytes += _divider(generator);

      bytes += _sectionHeader(generator, 'CASH COLLECTED');
      bytes += _amountRow(generator, 'Cash Collected', preview.cashCollected, bold: true);
      bytes += _divider(generator);

      bytes += _sectionHeader(generator, 'OTHER SUMMARY');
      bytes += _countRow(generator, 'Total Qty Sold', preview.totalQuantitySold);
      bytes += _divider(generator);

      bytes += _sectionHeader(generator, 'SALES BY CASHIER');
      for (final row in preview.salesByCashier) {
        bytes += _amountRow(
          generator,
          '${sanitizeForPrinter(row.cashierName)} [${row.transactionCount}]',
          row.salesTotal,
        );
      }
      bytes += _divider(generator);

      bytes += generator.text(
        sanitizeForPrinter(preview.note),
        styles: const PosStyles(align: PosAlign.center),
      );

      bytes += generator.feed(3);
      bytes += generator.cut();

      return Uint8List.fromList(bytes);
    });
  }

  List<int> _sectionHeader(Generator generator, String title) {
    return generator.text(sanitizeForPrinter(title), styles: const PosStyles(bold: true));
  }

  List<int> _divider(Generator generator) {
    return generator.text(
      '------------------------------------------------',
      styles: const PosStyles(align: PosAlign.center),
    );
  }

  List<int> _amountRow(Generator generator, String label, double amount, {bool bold = false}) {
    return generator.row([
      PosColumn(text: sanitizeForPrinter(label), width: 8, styles: PosStyles(bold: bold)),
      PosColumn(
        text: _moneyFormat.format(amount),
        width: 4,
        styles: PosStyles(align: PosAlign.right, bold: bold),
      ),
    ]);
  }

  List<int> _countRow(Generator generator, String label, int value) {
    return generator.row([
      PosColumn(text: sanitizeForPrinter(label), width: 8),
      PosColumn(text: '$value', width: 4, styles: const PosStyles(align: PosAlign.right)),
    ]);
  }

  String _periodLabel(DateTime? start, DateTime? end) {
    if (start == null || end == null) return 'No transactions yet';
    final format = DateFormat.yMd().add_jm();
    return sanitizeForPrinter(
      '${format.format(start.toLocal())} - ${format.format(end.toLocal())}',
    );
  }
}
