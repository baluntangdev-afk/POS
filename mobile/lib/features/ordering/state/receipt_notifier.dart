import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/services/print_service.dart';
import '../entities/receipt.dart';
import '../repositories/receipt_repository.dart';

final storeInfoProvider = FutureProvider.autoDispose<StoreInfoTableData?>((ref) {
  final db = ref.watch(databaseProvider);
  return db.storeInfoDao.getStoreInfo();
});

final receiptProvider =
    AsyncNotifierProvider.autoDispose.family<ReceiptNotifier, Receipt, int>(
  ReceiptNotifier.new,
  name: 'receiptProvider',
);

class ReceiptNotifier extends AsyncNotifier<Receipt> {
  ReceiptNotifier(this.saleId);

  final int saleId;

  @override
  Future<Receipt> build() async {
    final repository = ref.watch(receiptRepositoryProvider);
    final receipt = await repository.getById(saleId);
    if (receipt == null) throw StateError('Receipt $saleId not found.');
    return receipt;
  }

  Future<bool> printBuiltIn() => _print(PrintService.printReceiptBuiltIn);

  Future<bool> printOrderSlip() async {
    if (!state.hasValue) return false;
    final storeInfo = await ref.read(databaseProvider).storeInfoDao.getStoreInfo();
    return PrintService.printOrderSlip(
      state.requireValue,
      storeName: storeInfo?.storeName,
      terminalName: storeInfo?.terminalName,
    );
  }

  Future<bool> _print(
    Future<bool> Function(
      Receipt receipt, {
      String storeFooter,
      String? storeName,
      String? storeAddress,
      String? storeTin,
      String? terminalName,
    })
    printFn,
  ) async {
    if (!state.hasValue) return false;
    final db = ref.read(databaseProvider);
    final storeInfo = await db.storeInfoDao.getStoreInfo();
    return printFn(
      state.requireValue,
      storeFooter:
          (storeInfo?.receiptFooter.isNotEmpty ?? false) ? storeInfo!.receiptFooter : 'Thank You!',
      storeName: storeInfo?.storeName,
      storeAddress: storeInfo?.address,
      storeTin: storeInfo?.tin,
      terminalName: storeInfo?.terminalName,
    );
  }
}
