import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import 'tables/users_table.dart';
import 'tables/product_groups_table.dart';
import 'tables/products_table.dart';
import 'tables/product_variants_table.dart';
import 'tables/modifier_groups_table.dart';
import 'tables/modifier_options_table.dart';
import 'tables/product_modifier_groups_table.dart';
import 'tables/sales_table.dart';
import 'tables/sale_items_table.dart';
import 'tables/sale_item_modifiers_table.dart';
import 'tables/payments_table.dart';
import 'tables/refunds_table.dart';
import 'tables/refund_items_table.dart';
import 'tables/store_info_table.dart';
import 'tables/x_readings_table.dart';
import 'tables/daily_reports_table.dart';
import 'tables/z_readings_table.dart';
import 'tables/payment_methods_table.dart';
import 'tables/order_events_table.dart';
import 'tables/cashier_cash_funds_table.dart';
import 'tables/cartivo_products_table.dart';
import 'tables/cartivo_product_variants_table.dart';
import 'tables/cartivo_sync_state_table.dart';
import 'daos/users_dao.dart';
import 'daos/products_dao.dart';
import 'daos/sales_dao.dart';
import 'daos/store_info_dao.dart';
import 'daos/cashier_accounting_dao.dart';
import 'daos/order_events_dao.dart';
import 'daos/cartivo_products_dao.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    UsersTable,
    ProductGroupsTable,
    ProductsTable,
    ProductVariantsTable,
    ModifierGroupsTable,
    ModifierOptionsTable,
    ProductModifierGroupsTable,
    SalesTable,
    SaleItemsTable,
    SaleItemModifiersTable,
    PaymentsTable,
    RefundsTable,
    RefundItemsTable,
    StoreInfoTable,
    XReadingsTable,
    DailyReportsTable,
    ZReadingsTable,
    PaymentMethodsTable,
    OrderEventsTable,
    CashierCashFundsTable,
    CartivoProductsTable,
    CartivoProductVariantsTable,
    CartivoSyncStateTable,
  ],
  daos: [
    UsersDao,
    ProductsDao,
    SalesDao,
    StoreInfoDao,
    CashierAccountingDao,
    OrderEventsDao,
    CartivoProductsDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? _openDefaultConnection());

  // The background sync worker opens this same file; without a busy timeout
  // the app's own first write fails instantly with "database is locked".
  static QueryExecutor _openDefaultConnection() => driftDatabase(
        name: 'mobile_pos',
        native: DriftNativeOptions(
          setup: (db) => db.execute('PRAGMA busy_timeout = 5000'),
        ),
      );

  @override
  int get schemaVersion => 22;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await storeInfoDao.ensureStoreInfoExists();
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(xReadingsTable);
            await m.createTable(dailyReportsTable);
            await m.createTable(zReadingsTable);
          }
          if (from < 3) {
            await m.addColumn(storeInfoTable, storeInfoTable.tin);
            await m.createTable(paymentMethodsTable);
          }
          if (from < 4) {
            await m.addColumn(storeInfoTable, storeInfoTable.terminalName);
          }
          if (from < 5) {
            await m.addColumn(usersTable, usersTable.employeeId);
            await m.addColumn(usersTable, usersTable.phone);
            await m.addColumn(usersTable, usersTable.avatarUrl);
            await m.addColumn(usersTable, usersTable.isPinChanged);
          }
          if (from < 6) {
            await m.createTable(productVariantsTable);
            await m.createTable(productModifierGroupsTable);
            await m.addColumn(modifierGroupsTable, modifierGroupsTable.isActive);
            await m.addColumn(modifierOptionsTable, modifierOptionsTable.isActive);

            // Backfill one default variant per existing product, reading the
            // about-to-be-dropped `products.price` column directly via raw SQL —
            // the generated ProductsTable Dart class no longer exposes it.
            final existingProducts =
                await customSelect('SELECT id, price FROM products').get();
            for (final row in existingProducts) {
              await into(productVariantsTable).insert(ProductVariantsTableCompanion.insert(
                productId: row.read<int>('id'),
                name: 'Regular',
                price: row.read<double>('price'),
                isDefault: const Value(true),
                isActive: const Value(true),
              ));
            }

            // Backfill: link every existing modifier_groups row (which still has
            // a product_id column on disk at this point) to its original product
            // via the new junction table, and activate the group.
            final existingGroups =
                await customSelect('SELECT id, product_id FROM modifier_groups').get();
            for (final row in existingGroups) {
              await into(productModifierGroupsTable).insert(ProductModifierGroupsTableCompanion.insert(
                productId: row.read<int>('product_id'),
                modifierGroupId: row.read<int>('id'),
              ));
            }
            await customStatement('UPDATE modifier_groups SET is_active = 1');

            // Drop products.price. SQLite bundled with sqlite3_flutter_libs may not
            // support `ALTER TABLE ... DROP COLUMN`, so rebuild the table: create a
            // shadow table with the new (column-dropped) shape, copy data, swap it in.
            await customStatement('''
              CREATE TABLE products_new (
                id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
                group_id INTEGER NOT NULL REFERENCES product_groups (id),
                name TEXT NOT NULL,
                is_available INTEGER NOT NULL DEFAULT 1,
                image_url TEXT,
                sort_order INTEGER NOT NULL DEFAULT 0
              )
            ''');
            await customStatement('''
              INSERT INTO products_new (id, group_id, name, is_available, image_url, sort_order)
              SELECT id, group_id, name, is_available, image_url, sort_order FROM products
            ''');
            await customStatement('DROP TABLE products');
            await customStatement('ALTER TABLE products_new RENAME TO products');

            // Drop modifier_groups.product_id the same way.
            await customStatement('''
              CREATE TABLE modifier_groups_new (
                id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                is_required INTEGER NOT NULL DEFAULT 0,
                max_selections INTEGER NOT NULL DEFAULT 1,
                is_active INTEGER NOT NULL DEFAULT 1
              )
            ''');
            await customStatement('''
              INSERT INTO modifier_groups_new (id, name, is_required, max_selections, is_active)
              SELECT id, name, is_required, max_selections, is_active FROM modifier_groups
            ''');
            await customStatement('DROP TABLE modifier_groups');
            await customStatement('ALTER TABLE modifier_groups_new RENAME TO modifier_groups');
          }
          if (from < 7) {
            await m.addColumn(salesTable, salesTable.soNumber);
            await m.addColumn(salesTable, salesTable.voidReason);
            await m.addColumn(salesTable, salesTable.voidedAt);
            await m.addColumn(refundsTable, refundsTable.refundNumber);
            await m.addColumn(refundsTable, refundsTable.method);

            final existingSales = await customSelect('SELECT id FROM sales').get();
            for (final row in existingSales) {
              final id = row.read<int>('id');
              await customStatement(
                'UPDATE sales SET so_number = ? WHERE id = ?',
                ['SO-${id.toString().padLeft(6, '0')}', id],
              );
            }

            final existingRefunds = await customSelect('SELECT id FROM refunds').get();
            for (final row in existingRefunds) {
              final id = row.read<int>('id');
              await customStatement(
                'UPDATE refunds SET refund_number = ?, method = ? WHERE id = ?',
                ['RF-${id.toString().padLeft(6, '0')}', 'Cash Refund', id],
              );
            }
          }
          if (from < 8) {
            // Guarded with a column-existence check: if a prior run of this
            // migration was interrupted after adding some but not all of
            // these columns (e.g. a killed dev session), `user_version`
            // stays below 8 and this block re-runs from scratch on next
            // launch — a plain `addColumn` would then throw "duplicate
            // column name" on whatever already made it in.
            if (!await _hasColumn('sale_items', 'discount_type')) {
              await m.addColumn(saleItemsTable, saleItemsTable.discountType);
            }
            if (!await _hasColumn('sale_items', 'discount_beneficiary_id')) {
              await m.addColumn(saleItemsTable, saleItemsTable.discountBeneficiaryId);
            }
            if (!await _hasColumn('sale_items', 'discount_beneficiary_name')) {
              await m.addColumn(saleItemsTable, saleItemsTable.discountBeneficiaryName);
            }
            if (!await _hasColumn('sale_items', 'discount_amount')) {
              await m.addColumn(saleItemsTable, saleItemsTable.discountAmount);
            }
            if (!await _hasColumn('sale_items', 'vat_exempt_amount')) {
              await m.addColumn(saleItemsTable, saleItemsTable.vatExemptAmount);
            }
          }
          if (from < 9) {
            if (!await _hasColumn('x_readings', 'discounts_json')) {
              await m.addColumn(xReadingsTable, xReadingsTable.discountsJson);
            }
            if (!await _hasColumn('x_readings', 'total_discounts')) {
              await m.addColumn(xReadingsTable, xReadingsTable.totalDiscounts);
            }
            if (!await _hasColumn('x_readings', 'vatable_sales')) {
              await m.addColumn(xReadingsTable, xReadingsTable.vatableSales);
            }
            if (!await _hasColumn('x_readings', 'vat_amount')) {
              await m.addColumn(xReadingsTable, xReadingsTable.vatAmount);
            }
            if (!await _hasColumn('x_readings', 'vat_exempt_sales')) {
              await m.addColumn(xReadingsTable, xReadingsTable.vatExemptSales);
            }
            if (!await _hasColumn('x_readings', 'average_sale')) {
              await m.addColumn(xReadingsTable, xReadingsTable.averageSale);
            }
            if (!await _hasColumn('x_readings', 'highest_sale')) {
              await m.addColumn(xReadingsTable, xReadingsTable.highestSale);
            }
            if (!await _hasColumn('x_readings', 'lowest_sale')) {
              await m.addColumn(xReadingsTable, xReadingsTable.lowestSale);
            }
            if (!await _hasColumn('x_readings', 'cash_collected')) {
              await m.addColumn(xReadingsTable, xReadingsTable.cashCollected);
            }
            if (!await _hasColumn('z_readings', 'discounts_json')) {
              await m.addColumn(zReadingsTable, zReadingsTable.discountsJson);
            }
          }
          if (from < 10) {
            if (!await _hasColumn('x_readings', 'payment_ledgers_json')) {
              await m.addColumn(xReadingsTable, xReadingsTable.paymentLedgersJson);
            }
            if (!await _hasColumn('z_readings', 'payment_ledgers_json')) {
              await m.addColumn(zReadingsTable, zReadingsTable.paymentLedgersJson);
            }
          }
          if (from < 11) {
            if (!await _hasColumn('payments', 'cash_received')) {
              await m.addColumn(paymentsTable, paymentsTable.cashReceived);
            }
          }
          if (from < 12) {
            if (!await _hasColumn('store_info', 'store_id')) {
              await m.addColumn(storeInfoTable, storeInfoTable.storeId);
            }
          }
          if (from < 13) {
            await m.createTable(orderEventsTable);
          }
          if (from < 14) {
            // v14 briefly added order_events.sync_generation to drive a
            // generation-stamp sweep; that was replaced by a wipe-and-rebuild
            // history sync, so the column is no longer part of the schema.
            // Guarded so installs that ran the interim v14 (column present)
            // converge back to the column-less shape.
            if (await _hasColumn('order_events', 'sync_generation')) {
              await customStatement(
                'ALTER TABLE order_events DROP COLUMN sync_generation',
              );
            }
          }
          if (from < 15) {
            if (!await _hasColumn('sales', 'synced_at')) {
              await m.addColumn(salesTable, salesTable.syncedAt);
            }
            if (!await _hasColumn('refunds', 'synced_at')) {
              await m.addColumn(refundsTable, refundsTable.syncedAt);
            }
          }
          if (from < 16) {
            if (!await _hasColumn('sales', 'store_id')) {
              await m.addColumn(salesTable, salesTable.storeId);
              // Backfill: every sale created before this column existed was
              // made under whatever store this device is currently
              // configured for, since a device couldn't be reassigned to a
              // different store before this migration.
              final storeInfo = await storeInfoDao.getStoreInfo();
              final currentStoreId = storeInfo?.storeId ?? '';
              if (currentStoreId.isNotEmpty) {
                await customStatement(
                  "UPDATE sales SET store_id = ? WHERE store_id = ''",
                  [currentStoreId],
                );
              }
            }
          }
          if (from < 17) {
            await m.createTable(cartivoProductsTable);
            await m.createTable(cartivoProductVariantsTable);
            await m.createTable(cartivoSyncStateTable);
          }
          // v18 added sale_items.product_name + category_name behind a single
          // product_name check, so devices that ran an earlier v18 build with
          // only product_name never got category_name. v19 re-checks each
          // column on its own.
          if (from < 19) {
            // Snapshot names for existing sales from the legacy catalog,
            // falling back to Cartivo. Either catalog may be absent on disk.
            final hasLegacy = await _hasTable('products');
            final hasGroups = hasLegacy && await _hasTable('product_groups');
            final hasCartivo = await _hasTable('cartivo_products');
            if (!await _hasColumn('sale_items', 'product_name')) {
              await m.addColumn(saleItemsTable, saleItemsTable.productName);
              await _backfillSaleItems('product_name', [
                if (hasLegacy)
                  '(SELECT p.name FROM products p WHERE p.id = sale_items.product_id)',
                if (hasCartivo)
                  '(SELECT cp.name FROM cartivo_products cp WHERE cp.product_id = sale_items.product_id)',
              ]);
            }
            if (!await _hasColumn('sale_items', 'category_name')) {
              await m.addColumn(saleItemsTable, saleItemsTable.categoryName);
              await _backfillSaleItems('category_name', [
                if (hasGroups)
                  '(SELECT pg.name FROM products p JOIN product_groups pg ON pg.id = p.group_id '
                      'WHERE p.id = sale_items.product_id)',
                if (hasCartivo)
                  '(SELECT cp.category FROM cartivo_products cp WHERE cp.product_id = sale_items.product_id)',
              ]);
            }
          }
          if (from < 20) {
            // Cash fund (beginning balance) per cashier shift.
            await m.createTable(cashierCashFundsTable);
            if (!await _hasColumn('x_readings', 'starting_cash')) {
              await m.addColumn(xReadingsTable, xReadingsTable.startingCash);
            }
            if (!await _hasColumn('daily_reports', 'starting_cash')) {
              await m.addColumn(dailyReportsTable, dailyReportsTable.startingCash);
            }
          }
          if (from < 21) {
            // Drawer cash for the whole shift (since the cash fund opened).
            if (!await _hasColumn('x_readings', 'shift_cash_sales')) {
              await m.addColumn(xReadingsTable, xReadingsTable.shiftCashSales);
            }
            if (!await _hasColumn('x_readings', 'cash_refunds')) {
              await m.addColumn(xReadingsTable, xReadingsTable.cashRefunds);
            }
            if (!await _hasColumn('daily_reports', 'shift_cash_sales')) {
              await m.addColumn(dailyReportsTable, dailyReportsTable.shiftCashSales);
            }
            if (!await _hasColumn('daily_reports', 'cash_refunds')) {
              await m.addColumn(dailyReportsTable, dailyReportsTable.cashRefunds);
            }
          }
          if (from < 22) {
            // Paid online (QR / Cartivo) orders listed on X and Z readings.
            if (!await _hasColumn('x_readings', 'online_orders_json')) {
              await m.addColumn(xReadingsTable, xReadingsTable.onlineOrdersJson);
            }
            if (!await _hasColumn('z_readings', 'online_orders_json')) {
              await m.addColumn(zReadingsTable, zReadingsTable.onlineOrdersJson);
            }
          }
        },
        beforeOpen: (details) async {
          await _addMissingNullableColumns();
          await _ensureCashMethod();
          // A sync killed mid-run leaves 'syncing' behind; nothing is running now.
          await customStatement(
            "UPDATE cartivo_sync_state SET status = 'idle' WHERE status = 'syncing'",
          );
        },
      );

  // Cash is how most shops get paid, so it always exists and can't be removed.
  Future<void> _ensureCashMethod() => customStatement(
    "INSERT INTO payment_methods (label, sort_order) SELECT 'Cash', 0 "
    'WHERE NOT EXISTS '
    "(SELECT 1 FROM payment_methods WHERE LOWER(label) = 'cash')",
  );

  // Safety net: adds any nullable column declared in the Dart tables but
  // missing on disk (e.g. a migration that was skipped or half-applied), so
  // inserts don't fail with "no column named ...".
  Future<void> _addMissingNullableColumns() async {
    final m = createMigrator();
    for (final table in allTables) {
      final rows = await customSelect('PRAGMA table_info(${table.actualTableName})').get();
      if (rows.isEmpty) {
        await m.createTable(table);
        continue;
      }
      final existing = rows.map((r) => r.read<String>('name')).toSet();
      for (final column in table.$columns) {
        if (existing.contains(column.$name)) continue;
        if (column.$nullable) {
          await m.addColumn(table, column);
        } else {
          debugPrint('Schema drift: ${table.actualTableName}.${column.$name} is missing (NOT NULL, cannot auto-add)');
        }
      }
    }
  }

  Future<bool> _hasTable(String table) async {
    final rows = await customSelect(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable.withString(table)],
    ).get();
    return rows.isNotEmpty;
  }

  Future<void> _backfillSaleItems(String column, List<String> sources) async {
    if (sources.isEmpty) return;
    final value = sources.length == 1 ? sources.single : 'COALESCE(${sources.join(', ')})';
    await customStatement('UPDATE sale_items SET $column = $value');
  }

  Future<bool> _hasColumn(String table, String column) async {
    final rows = await customSelect('PRAGMA table_info($table)').get();
    return rows.any((r) => r.read<String>('name') == column);
  }
}
