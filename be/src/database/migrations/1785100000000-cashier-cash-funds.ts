import { MigrationInterface, QueryRunner } from 'typeorm';

/**
 * Cashier cash fund (a.k.a. beginning balance / starting cash): the cash a cashier declares in
 * their drawer before the shift starts. One row stays open (closed_at IS NULL) per cashier until
 * they close their Daily Report, which ends the shift.
 *
 * Not related to Z-Reading's `beginning_balance`, which is the cumulative sales grand total.
 */
export class CashierCashFunds1785100000000 implements MigrationInterface {
  name = 'CashierCashFunds1785100000000';

  public async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`
      CREATE TABLE "cashier_cash_funds" (
        "id" uuid NOT NULL,
        "cashier_id" integer NOT NULL,
        "amount" numeric(14,2) NOT NULL,
        "opened_at" timestamp NOT NULL DEFAULT now(),
        "closed_at" timestamp,
        "daily_report_id" uuid,
        "created_at" timestamp NOT NULL DEFAULT now(),
        "updated_at" timestamp NOT NULL DEFAULT now(),
        CONSTRAINT "PK_cashier_cash_funds" PRIMARY KEY ("id"),
        CONSTRAINT "CHK_cashier_cash_funds_amount" CHECK ("amount" >= 0)
      )
    `);
    await queryRunner.query(`
      ALTER TABLE "cashier_cash_funds"
        ADD CONSTRAINT "FK_cashier_cash_funds_cashier"
        FOREIGN KEY ("cashier_id") REFERENCES "users"("id")
        ON DELETE NO ACTION ON UPDATE NO ACTION
    `);
    await queryRunner.query(`
      ALTER TABLE "cashier_cash_funds"
        ADD CONSTRAINT "FK_cashier_cash_funds_daily_report"
        FOREIGN KEY ("daily_report_id") REFERENCES "cashier_daily_reports"("id")
        ON DELETE NO ACTION ON UPDATE NO ACTION
    `);
    // At most one open fund per cashier.
    await queryRunner.query(`
      CREATE UNIQUE INDEX "uq_cashier_cash_funds_open_per_cashier"
        ON "cashier_cash_funds" ("cashier_id") WHERE "closed_at" IS NULL
    `);
  }

  public async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`DROP INDEX "uq_cashier_cash_funds_open_per_cashier"`);
    await queryRunner.query(
      `ALTER TABLE "cashier_cash_funds" DROP CONSTRAINT "FK_cashier_cash_funds_daily_report"`,
    );
    await queryRunner.query(
      `ALTER TABLE "cashier_cash_funds" DROP CONSTRAINT "FK_cashier_cash_funds_cashier"`,
    );
    await queryRunner.query(`DROP TABLE "cashier_cash_funds"`);
  }
}
