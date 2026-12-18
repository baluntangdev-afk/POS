/// One cashier shift's drawer: the cash fund declared at the start and the
/// cash that moved through the drawer until the shift closed (or now).
class CashFundExportRow {
  final String cashierName;
  final DateTime openedAt;
  final DateTime? closedAt;
  final double startingCash;
  final double cashSales;
  final double cashRefunds;

  const CashFundExportRow({
    required this.cashierName,
    required this.openedAt,
    required this.closedAt,
    required this.startingCash,
    required this.cashSales,
    required this.cashRefunds,
  });

  double get expectedCashInDrawer => startingCash + cashSales - cashRefunds;
}
