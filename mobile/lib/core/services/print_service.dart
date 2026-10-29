import '../../features/cashier_accounting/daily_report/entities/daily_report_data.dart';
import '../../features/cashier_accounting/x_reading/entities/x_reading_data.dart';
import '../../features/cashier_accounting/z_reading/entities/z_reading_data.dart';
import '../../features/ordering/entities/receipt.dart';
import 'built_in_printer.dart';
import 'receipt_print_document.dart';
import 'report_print_document.dart';

abstract final class PrintService {
  static Future<bool> printReceipt(
    Receipt receipt, {
    String storeFooter = 'Thank You!',
    String? storeName,
    String? storeAddress,
    String? storeTin,
    String? terminalName,
  }) {
    final document = ReceiptPrintDocument.build(
      receipt,
      storeName: storeName,
      storeAddress: storeAddress,
      storeTin: storeTin,
      terminalName: terminalName,
      storeFooter: storeFooter,
    );
    return _printDocument(document);
  }

  static Future<bool> printReceiptBuiltIn(
    Receipt receipt, {
    String storeFooter = 'Thank You!',
    String? storeName,
    String? storeAddress,
    String? storeTin,
    String? terminalName,
  }) {
    final document = ReceiptPrintDocument.build(
      receipt,
      storeName: storeName,
      storeAddress: storeAddress,
      storeTin: storeTin,
      terminalName: terminalName,
      storeFooter: storeFooter,
    );
    return BuiltInPrinter.print(document);
  }

  static Future<bool> printOrderSlip(
    Receipt receipt, {
    String? storeName,
    String? terminalName,
  }) {
    return _printDocument(
      ReceiptPrintDocument.buildOrderSlip(
        receipt,
        storeName: storeName,
        terminalName: terminalName,
      ),
    );
  }

  static Future<bool> printXReading(
    XReadingData data, {
    String currency = 'PHP',
  }) {
    return _printDocument(
      XReadingPrintDocument.build(data, currency: currency),
    );
  }

  static Future<bool> printDailyReport(
    DailyReportData data, {
    String currency = 'PHP',
  }) {
    return _printDocument(
      DailyReportPrintDocument.build(data, currency: currency),
    );
  }

  static Future<bool> printZReading(
    ZReadingData data, {
    String currency = 'PHP',
  }) {
    return _printDocument(
      ZReadingPrintDocument.build(data, currency: currency),
    );
  }

  /// Every document type (receipt, X-Reading, Daily Report, Z-Reading) goes
  /// through the device's built-in thermal printer. A device without one
  /// reports a failed print, and the receipt screen hides the print buttons.
  static Future<bool> _printDocument(List<PrintInstruction> document) async {
    if (!await BuiltInPrinter.isAvailable()) return false;
    return BuiltInPrinter.print(document);
  }
}
