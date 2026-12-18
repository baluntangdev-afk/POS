import 'package:drift/drift.dart';
import 'users_table.dart';

/// A cashier's cash fund (beginning balance): the cash counted in the drawer
/// before selling. A fund stays open until the cashier closes their Daily
/// Report, which sets [closedAt].
class CashierCashFundsTable extends Table {
  @override
  String get tableName => 'cashier_cash_funds';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get cashierId => integer().references(UsersTable, #id)();
  RealColumn get amount => real()();
  DateTimeColumn get openedAt => dateTime()();
  DateTimeColumn get closedAt => dateTime().nullable()();
}
