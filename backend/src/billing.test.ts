import bcrypt from 'bcryptjs';
import request from 'supertest';
import { randomUUID } from 'node:crypto';
import { before, describe, it } from 'node:test';
import { equal, ok, throws } from 'node:assert/strict';
import { createApp } from './app';
import { HttpError } from './auth';
import { BillingRepository, CreateInvoiceRequest, Invoice } from './billing-types';
import {
  addAmounts,
  amountToMoney,
  calculateItemTax,
  calculateItemTaxAmount,
  compareAmounts,
  centsToMoney,
  configuredLineTotalCents,
  configuredPackPriceCents,
  lineTotalCents,
  lineTotalAmount,
  invoiceAmount,
  microsToUnitPrice,
  subtractAmounts,
  unitPriceMicros,
  validateGstSettings,
  validateInvoiceRequest,
} from './billing-validation';
import {
  calculateSavedSellingUnitLine,
  calculateSellingUnitLine,
} from './selling-unit-calculation';
import {
  divideDecimalAmount,
  multiplyDecimalAmount,
  parseDecimalAmount,
} from './money';
import { PublicUser, StoredUser, UserRole } from './types';

const secret = 'test-only-billing-jwt-secret-with-more-than-thirty-two-bytes';

class BillingTestAuthRepository {
  private readonly users = new Map<string, StoredUser>();

  async findByUsername(username: string): Promise<StoredUser | null> {
    return this.users.get(username.toLowerCase()) ?? null;
  }

  async findById(id: string): Promise<PublicUser | null> {
    for (const user of this.users.values()) {
      if (user.id === id) return { id, username: user.username, role: user.role };
    }
    return null;
  }

  async createCashier(): Promise<PublicUser> {
    throw new Error('Not used in billing tests.');
  }

  async add(username: string, id: string, role: UserRole, password: string) {
    this.users.set(username.toLowerCase(), {
      id,
      username,
      role,
      passwordHash: await bcrypt.hash(password, 4),
    });
  }
}

class FakeBillingRepository implements BillingRepository {
  readonly saved = new Map<string, Invoice>();
  readonly fingerprints = new Map<string, string>();
  shouldFail = false;
  stock = 12;
  settings = {
    gstEnabled: false,
    gstRate: '0.00',
    priceMode: 'exclusive' as const,
    stateCode: '33',
    businessName: 'Thanigai Stores',
    businessAddress: '',
    businessPhone: '',
    gstin: '',
    updatedAt: new Date().toISOString(),
  };

  async getGstSettings() {
    return this.settings;
  }

  async updateGstSettings(value: Omit<typeof this.settings, 'updatedAt'>) {
    this.settings = { ...value, updatedAt: new Date().toISOString() };
    return this.settings;
  }

  async createInvoice(createdBy: string, value: CreateInvoiceRequest) {
    const fingerprint = JSON.stringify(
      {
        items: [...value.items].sort((left, right) =>
          left.productId.localeCompare(right.productId),
        ),
        saleStateCode: value.saleStateCode,
        payments: [...value.payments].sort((left, right) =>
          left.method.localeCompare(right.method),
        ),
      },
    );
    const prior = this.saved.get(value.idempotencyKey);
    if (prior) {
      if (this.fingerprints.get(value.idempotencyKey) !== fingerprint) {
        throw new HttpError(
          409,
          'This idempotency key was already used for a different cart.',
        );
      }
      return { invoice: prior, replayed: true };
    }
    if (this.shouldFail) throw new Error('Injected database failure.');
    const lineAmounts = value.items.map((item) =>
      lineTotalAmount(item.unitPrice ?? '2.50', item.quantity),
    );
    const taxableAmount = lineAmounts.reduce(
      (sum, amount) => addAmounts(sum, amount),
      invoiceAmount('0'),
    );
    const gstAmount =
      value.invoiceType === 'bulk' && this.settings.gstEnabled
        ? value.items.reduce((sum, item, index) => {
            const rate = parseDecimalAmount(item.gstRate ?? '0');
            const tax = divideDecimalAmount(
              multiplyDecimalAmount(lineAmounts[index]!, rate),
              100n,
            );
            return addAmounts(sum, tax);
          }, invoiceAmount('0'))
        : invoiceAmount('0');
    const totalAmount =
      value.invoiceType === 'bulk'
        ? addAmounts(taxableAmount, gstAmount)
        : taxableAmount;
    const paidAmount = value.payments.reduce(
      (sum, payment) => addAmounts(sum, invoiceAmount(payment.amount)),
      invoiceAmount('0'),
    );
    if (compareAmounts(paidAmount, totalAmount) !== 0) {
      throw new HttpError(400, 'Payment total must equal the invoice total.');
    }
    const invoice: Invoice = {
      id: String(this.saved.size + 1),
      invoiceNumber: `INV-2026-${String(this.saved.size + 1).padStart(8, '0')}`,
      createdBy,
      cashierName: createdBy === '1' ? 'owner' : 'till',
      subtotal: amountToMoney(totalAmount),
      discountAmount: value.discountAmount,
      grandTotal: amountToMoney(totalAmount),
      gstEnabled: false,
      priceMode: 'exclusive',
      shopStateCode: '33',
      saleStateCode: value.saleStateCode,
      businessName: this.settings.businessName,
      businessAddress: this.settings.businessAddress,
      businessPhone: this.settings.businessPhone,
      gstin: this.settings.gstin,
      taxableAmount: amountToMoney(totalAmount),
      cgstAmount: '0.00',
      sgstAmount: '0.00',
      igstAmount: '0.00',
      totalTax: '0.00',
      createdAt: new Date().toISOString(),
      payments: value.payments,
      items: value.items.map((item) => ({
        id: '1',
        productId: item.productId,
        productName: 'Test Apple',
        sku: 'APPLE-1',
        unit: 'kg',
        unitPrice: item.unitPrice ?? '2.50',
        quantity: item.quantity,
        lineTotal: amountToMoney(
          lineTotalAmount(item.unitPrice ?? '2.50', item.quantity),
        ),
        gstRate: '5.00',
        taxableAmount: amountToMoney(
          lineTotalAmount(item.unitPrice ?? '2.50', item.quantity),
        ),
        cgstAmount: '0.00',
        sgstAmount: '0.00',
        igstAmount: '0.00',
      })),
    };
    this.saved.set(value.idempotencyKey, invoice);
    this.fingerprints.set(value.idempotencyKey, fingerprint);
    return { invoice, replayed: false };
  }

  async findInvoiceById(id: string) {
    return [...this.saved.values()].find((invoice) => invoice.id === id) ?? null;
  }

  async updateInvoice(id: string, actorId: string, value: CreateInvoiceRequest) {
    const existing = await this.findInvoiceById(id);
    if (!existing || this.voided.has(id)) return null;
    if (this.shouldFail) throw new Error('Injected database failure.');
    const totalAmount = value.items.reduce(
      (sum, item) =>
        addAmounts(
          sum,
          lineTotalAmount(item.unitPrice ?? '2.50', item.quantity),
        ),
      invoiceAmount('0'),
    );
    const paidAmount = value.payments.reduce(
      (sum, payment) => addAmounts(sum, invoiceAmount(payment.amount)),
      invoiceAmount('0'),
    );
    if (compareAmounts(paidAmount, totalAmount) !== 0) {
      throw new HttpError(400, 'Payment total must equal the invoice total.');
    }
    const updated: Invoice = {
      ...existing,
      createdBy: actorId,
      subtotal: amountToMoney(totalAmount),
      grandTotal: amountToMoney(totalAmount),
      discountAmount: value.discountAmount,
      payments: value.payments,
      items: value.items.map((item) => ({
        id: '1',
        productId: item.productId,
        productName: 'Test Apple',
        sku: 'APPLE-1',
        unit: 'kg',
        unitPrice: item.unitPrice ?? '2.50',
        quantity: item.quantity,
        lineTotal: amountToMoney(
          lineTotalAmount(item.unitPrice ?? '2.50', item.quantity),
        ),
        gstRate: '5.00',
        taxableAmount: amountToMoney(
          lineTotalAmount(item.unitPrice ?? '2.50', item.quantity),
        ),
        cgstAmount: '0.00',
        sgstAmount: '0.00',
        igstAmount: '0.00',
      })),
    };
    const key = [...this.saved.entries()].find(
      ([, invoice]) => invoice.id === id,
    )?.[0];
    if (key) this.saved.set(key, updated);
    return updated;
  }

  async listInvoices(limit: number) {
    return [...this.saved.values()]
      .filter((invoice) => !this.voided.has(invoice.id))
      .slice(-limit)
      .reverse();
  }

  readonly voided = new Set<string>();

  async voidInvoice(id: string) {
    if (!(await this.findInvoiceById(id)) || this.voided.has(id)) return false;
    this.voided.add(id);
    return true;
  }
}

const validBody = {
  idempotencyKey: '550e8400-e29b-41d4-a716-446655440000',
  saleStateCode: '33',
  discountAmount: '0.00',
  gstAmount: '0.00',
  payments: [{ method: 'cash', amount: '2.8125' }],
  items: [{ productId: '10', quantity: '1.125' }],
};

describe('billing API', () => {
  const auth = new BillingTestAuthRepository();
  const billing = new FakeBillingRepository();
  const app = createApp({
    jwtSecret: secret,
    repository: auth,
    billingRepository: billing,
  });
  let adminToken = '';
  let cashierToken = '';

  before(async () => {
    await auth.add('owner', '1', 'admin', 'Admin-password-123');
    await auth.add('till', '2', 'cashier', 'Cashier-password-123');
    adminToken = (
      await request(app)
        .post('/auth/login')
        .send({ username: 'owner', password: 'Admin-password-123' })
    ).body.token;
    cashierToken = (
      await request(app)
        .post('/auth/login')
        .send({ username: 'till', password: 'Cashier-password-123' })
    ).body.token;
  });

  it('allows Admin and Cashier invoice creation, but requires authentication', async () => {
    await request(app).post('/invoices').send(validBody).expect(401);
    const response = await request(app)
      .post('/invoices')
      .set('Authorization', `Bearer ${cashierToken}`)
      .send(validBody)
      .expect(201);
    equal(response.body.invoice.subtotal, '2.8125');
    equal(response.body.invoice.grandTotal, '2.8125');
    equal(response.body.invoice.items[0].productName, 'Test Apple');
    equal(response.body.invoice.cashierName, 'till');
    const adminBill = await request(app)
      .post('/invoices')
      .set('Authorization', `Bearer ${adminToken}`)
      .send({
        ...validBody,
        idempotencyKey: '550e8400-e29b-41d4-a716-446655440001',
      })
      .expect(201);
    equal(adminBill.body.invoice.createdBy, '1');
  });

  it('saves the amount entered for a product instead of its catalog price', async () => {
    const response = await request(app)
      .post('/invoices')
      .set('Authorization', `Bearer ${cashierToken}`)
      .send({
        ...validBody,
        idempotencyKey: '550e8400-e29b-41d4-a716-446655440005',
        items: [{ productId: '10', quantity: '1', unitPrice: '8.75' }],
        payments: [{ method: 'cash', amount: '8.75' }],
      })
      .expect(201);
    equal(response.body.invoice.items[0].unitPrice, '8.75');
    equal(response.body.invoice.items[0].lineTotal, '8.75');
    equal(response.body.invoice.grandTotal, '8.75');
  });

  it('saves arbitrary-precision prices and exact product totals', async () => {
    for (const [price, total, key] of [
      ['10.567', '31.701', '550e8400-e29b-41d4-a716-446655440030'],
      [
        '10.123456',
        '30.370368',
        '550e8400-e29b-41d4-a716-446655440031',
      ],
    ]) {
      const response = await request(app)
        .post('/invoices')
        .set('Authorization', `Bearer ${cashierToken}`)
        .send({
          ...validBody,
          idempotencyKey: key,
          invoiceType: 'bulk',
          items: [
            {
              productId: '10',
              quantity: '3',
              unitPrice: price,
              hsnCode: 'TEST',
              gstRate: '0',
            },
          ],
          payments: [{ method: 'cash', amount: total }],
        })
        .expect(201);
      equal(response.body.invoice.items[0].unitPrice, price);
      equal(response.body.invoice.items[0].lineTotal, total);
      equal(response.body.invoice.subtotal, total);
      equal(response.body.invoice.grandTotal, total);
      equal(response.body.invoice.payments[0].amount, total);
    }
  });

  it('matches split payment totals to the calculated bulk Grand Total', async () => {
    billing.settings.gstEnabled = true;
    billing.settings.gstRate = '5.00';
    const key = '550e8400-e29b-41d4-a716-446655440032';
    await request(app)
      .post('/invoices')
      .set('Authorization', `Bearer ${cashierToken}`)
      .send({
        ...validBody,
        idempotencyKey: key,
        invoiceType: 'bulk',
        items: [
          {
            productId: '10',
            quantity: '3',
            unitPrice: '10.567',
            hsnCode: 'TEST',
            gstRate: '5',
          },
        ],
        payments: [
          { method: 'cash', amount: '31.700' },
          { method: 'upi', amount: '1.58605' },
        ],
      })
      .expect(201);

    await request(app)
      .post('/invoices')
      .set('Authorization', `Bearer ${cashierToken}`)
      .send({
        ...validBody,
        idempotencyKey: '550e8400-e29b-41d4-a716-446655440033',
        invoiceType: 'bulk',
        items: [
          {
            productId: '10',
            quantity: '3',
            unitPrice: '10.567',
            hsnCode: 'TEST',
            gstRate: '5',
          },
        ],
        payments: [
          { method: 'cash', amount: '31.69' },
          { method: 'upi', amount: '0.01' },
        ],
      })
      .expect(400);
    billing.settings.gstEnabled = false;
    billing.settings.gstRate = '0.00';
  });

  it('allows authenticated staff to retrieve and reprint saved invoices without checkout', async () => {
    const beforeCount = billing.saved.size;
    const beforeStock = billing.stock;
    await request(app).get('/invoices').expect(401);
    const list = await request(app)
      .get('/invoices?limit=20')
      .set('Authorization', `Bearer ${cashierToken}`)
      .expect(200);
    equal(list.body.invoices.length, beforeCount);
    const id = list.body.invoices[0].id;
    const first = await request(app)
      .get(`/invoices/${id}`)
      .set('Authorization', `Bearer ${cashierToken}`)
      .expect(200);
    const reprint = await request(app)
      .get(`/invoices/${id}`)
      .set('Authorization', `Bearer ${cashierToken}`)
      .expect(200);
    equal(reprint.body.invoice.invoiceNumber, first.body.invoice.invoiceNumber);
    equal(billing.saved.size, beforeCount);
    equal(billing.stock, beforeStock);
    await request(app)
      .delete(`/admin/invoices/${id}`)
      .set('Authorization', `Bearer ${cashierToken}`)
      .expect(403);
    await request(app)
      .delete(`/admin/invoices/${id}`)
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(204);
    const savedAfterVoid = await request(app)
      .get(`/invoices/${id}`)
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);
    equal(savedAfterVoid.body.invoice.invoiceNumber, first.body.invoice.invoiceNumber);
    equal(billing.saved.size, beforeCount);
    const listAfterVoid = await request(app)
      .get('/invoices?limit=20')
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(200);
    equal(
      listAfterVoid.body.invoices.some((invoice: Invoice) => invoice.id === id),
      false,
    );
    await request(app)
      .delete(`/admin/invoices/${id}`)
      .set('Authorization', `Bearer ${adminToken}`)
      .expect(404);
    await request(app)
      .get('/invoices/not-an-id')
      .set('Authorization', `Bearer ${cashierToken}`)
      .expect(400);
    await request(app)
      .get('/invoices?limit=101')
      .set('Authorization', `Bearer ${cashierToken}`)
      .expect(400);
    await request(app)
      .get('/invoices/999999')
      .set('Authorization', `Bearer ${cashierToken}`)
      .expect(404);
  });

  it('updates a saved invoice without allocating a new invoice number', async () => {
    const beforeCount = billing.saved.size;
    const created = await request(app)
      .post('/invoices')
      .set('Authorization', `Bearer ${cashierToken}`)
      .send({
        ...validBody,
        idempotencyKey: randomUUID(),
      })
      .expect(201);
    const invoiceId = created.body.invoice.id as string;
    const invoiceNumber = created.body.invoice.invoiceNumber as string;
    const updated = await request(app)
      .put(`/invoices/${invoiceId}`)
      .set('Authorization', `Bearer ${cashierToken}`)
      .send({
        ...validBody,
        idempotencyKey: randomUUID(),
        items: [{ productId: '10', quantity: '2', unitPrice: '3.00' }],
        payments: [{ method: 'upi', amount: '6.00' }],
      })
      .expect(200);
    equal(updated.body.invoice.invoiceNumber, invoiceNumber);
    equal(updated.body.invoice.grandTotal, '6.00');
    equal(updated.body.invoice.items[0].quantity, '2.000');
    equal(updated.body.invoice.payments[0].method, 'upi');
    equal(billing.saved.size, beforeCount + 1);
  });

  it('allows only Admin to update GST settings and lets signed-in staff read them', async () => {
    await request(app).get('/settings/gst').expect(401);
    await request(app)
      .put('/admin/settings/gst')
      .set('Authorization', `Bearer ${cashierToken}`)
      .send({ gstEnabled: true, gstRate: '5.00', stockTrackingEnabled: false, priceMode: 'inclusive', stateCode: '33' })
      .expect(403);
    const updated = await request(app)
      .put('/admin/settings/gst')
      .set('Authorization', `Bearer ${adminToken}`)
      .send({ gstEnabled: true, gstRate: '5.00', stockTrackingEnabled: true, priceMode: 'inclusive', stateCode: '33', businessPhone: '555-0100' })
      .expect(200);
    equal(updated.body.settings.gstEnabled, true);
    equal(updated.body.settings.gstRate, '5.00');
    equal(updated.body.settings.stockTrackingEnabled, undefined);
    const read = await request(app)
      .get('/settings/gst')
      .set('Authorization', `Bearer ${cashierToken}`)
      .expect(200);
    equal(read.body.settings.priceMode, 'inclusive');
    equal(read.body.settings.businessPhone, '555-0100');
    await request(app)
      .put('/admin/settings/gst')
      .set('Authorization', `Bearer ${adminToken}`)
      .send({ gstEnabled: 'yes', gstRate: '5.00', stockTrackingEnabled: false, priceMode: 'weird', stateCode: 'X' })
      .expect(400);
  });

  it('rejects short or excessive payments and invalid methods', async () => {
    for (const payments of [
      [{ method: 'cash', amount: '2.80' }],
      [{ method: 'cash', amount: '2.82' }],
      [{ method: 'bitcoin', amount: '2.81' }],
      [
        { method: 'cash', amount: '1.00' },
        { method: 'cash', amount: '1.81' },
      ],
    ]) {
      await request(app)
        .post('/invoices')
        .set('Authorization', `Bearer ${cashierToken}`)
        .send({ ...validBody, idempotencyKey: randomUUID(), payments })
        .expect(400);
    }
  });

  it('replays the same invoice for a retried idempotency key', async () => {
    const beforeCount = billing.saved.size;
    const body = {
      ...validBody,
      idempotencyKey: '550e8400-e29b-41d4-a716-446655440002',
    };
    const first = await request(app)
      .post('/invoices')
      .set('Authorization', `Bearer ${cashierToken}`)
      .send(body)
      .expect(201);
    const retry = await request(app)
      .post('/invoices')
      .set('Authorization', `Bearer ${cashierToken}`)
      .send(body)
      .expect(200);
    equal(retry.body.replayed, true);
    equal(retry.body.invoice.invoiceNumber, first.body.invoice.invoiceNumber);
    await request(app)
      .post('/invoices')
      .set('Authorization', `Bearer ${cashierToken}`)
      .send({ ...body, items: [{ productId: '10', quantity: '2.125' }] })
      .expect(409);
    equal(billing.saved.size, beforeCount + 1);
  });

  it('rejects empty, duplicate, invalid, and excessive-precision quantities', async () => {
    for (const body of [
      { ...validBody, items: [] },
      {
        ...validBody,
        items: [
          { productId: '10', quantity: '1' },
          { productId: '10', quantity: '2' },
        ],
      },
      { ...validBody, items: [{ productId: '10', quantity: '0' }] },
      { ...validBody, items: [{ productId: '10', quantity: '-1' }] },
      { ...validBody, items: [{ productId: '10', quantity: '1.0001' }] },
      {
        ...validBody,
        items: [{ productId: '10', quantity: '1', unitPrice: '-1' }],
      },
      { ...validBody, idempotencyKey: 'invalid-key' },
    ]) {
      await request(app)
        .post('/invoices')
        .set('Authorization', `Bearer ${adminToken}`)
        .send(body)
        .expect(400);
    }
  });

  it('does not block large quantities regardless of legacy stock settings', async () => {
    await request(app)
      .post('/invoices')
      .set('Authorization', `Bearer ${cashierToken}`)
      .send({
        ...validBody,
        idempotencyKey: '550e8400-e29b-41d4-a716-446655440003',
        items: [{ productId: '10', quantity: '99' }],
        payments: [{ method: 'cash', amount: '247.50' }],
      })
      .expect(201);

    billing.shouldFail = true;
    const failed = await request(app)
      .post('/invoices')
      .set('Authorization', `Bearer ${cashierToken}`)
      .send({
        ...validBody,
        idempotencyKey: '550e8400-e29b-41d4-a716-446655440004',
      })
      .expect(500);
    equal(failed.body.status, 'error');
    billing.shouldFail = false;
    equal(failed.body.status, 'error');
  });

  it('accepts fractional quantities for packet and piece products', () => {
    for (const quantity of ['0.125', '1.500', '250.000']) {
      const parsed = validateInvoiceRequest({
        ...validBody,
        items: [{ productId: '10', quantity }],
      });
      equal(parsed.items[0].quantity, quantity);
    }
  });

  it('accepts per-item GST and HSN overrides only for bulk invoices', () => {
    const parsed = validateInvoiceRequest({
      ...validBody,
      invoiceType: 'bulk',
      items: [
        {
          productId: '10',
          quantity: '1',
          hsnCode: ' ab123 ',
          gstRate: '5.5',
        },
      ],
    });
    equal(parsed.items[0].hsnCode, 'AB123');
    equal(parsed.items[0].gstRate, '5.5');

    throws(
      () =>
        validateInvoiceRequest({
          ...validBody,
          invoiceType: 'bulk',
          items: [{ productId: '10', quantity: '1', gstRate: '100.01' }],
        }),
      /GST rate must be between 0 and 100 percent/,
    );
    throws(
      () =>
        validateInvoiceRequest({
          ...validBody,
          items: [{ productId: '10', quantity: '1', gstRate: '5' }],
        }),
      /only supported on bulk invoices/,
    );
  });
});

describe('decimal-safe billing calculations', () => {
  it('reuses saved invoice price bases when product configuration changes', () => {
    const savedMeasurement = calculateSavedSellingUnitLine({
      snapshot: {
        unit: 'g',
        sellingUnit: 'gm',
        packSize: '1.000',
        unitMeasurement: '1 gm',
        conversionFactor: '1.000',
        priceBasisQuantity: '6.000',
        priceBasisUnit: 'g',
        priceBasisType: 'original_portion',
        priceBasisPrice: '10.00',
        unitPrice: '10.00',
      },
      quantity: '12.000',
      productName: 'Loose Roses',
      currentProductUnit: 'kg',
    });

    equal(savedMeasurement.unitPrice, '10.00');
    equal(savedMeasurement.lineTotalCents, 12000n);
    equal(savedMeasurement.stockQuantityMilli, 72n);
    equal(savedMeasurement.priceBasisPrice, '10.00');
    equal(savedMeasurement.priceBasisType, 'original_portion');

    const savedConfiguredUnit = calculateSavedSellingUnitLine({
      snapshot: {
        unit: 'piece',
        sellingUnit: 'Box',
        packSize: '5.000',
        unitMeasurement: '5 piece',
        conversionFactor: '5.000',
        priceBasisQuantity: '5.000',
        priceBasisUnit: 'piece',
        priceBasisType: 'configured_unit',
        priceBasisPrice: '6.25',
        unitPrice: '6.25',
      },
      quantity: '2.000',
      productName: 'Soap',
      currentProductUnit: 'piece',
    });

    equal(savedConfiguredUnit.lineTotalCents, 1250n);
    equal(savedConfiguredUnit.stockQuantityMilli, 10000n);
    equal(savedConfiguredUnit.unitPrice, '6.25');
    equal(savedConfiguredUnit.sellingUnit, 'Box');
  });

  it('requires a configured shop state before enabling GST', () => {
    throws(
      () =>
        validateGstSettings({
          gstEnabled: true,
          gstRate: '5.00',
          priceMode: 'exclusive',
          stateCode: '00',
        }),
      /Set the shop state code/,
    );
  });

  it('validates the Settings GST rate and rejects manual invoice tax', () => {
    throws(
      () =>
        validateGstSettings({
          gstEnabled: true,
          gstRate: '100.01',
          priceMode: 'exclusive',
          stateCode: '33',
        }),
      /GST rate must be between 0 and 100 percent/,
    );
    throws(
      () => validateInvoiceRequest({ ...validBody, gstAmount: '0.01' }),
      /GST is calculated from the saved Settings rate/,
    );
  });

  it('rounds each item to cents, then sums exact integer cents', () => {
    const first = lineTotalCents('0.10', '0.250');
    const second = lineTotalCents('2.35', '1.125');
    equal(centsToMoney(first), '0.03');
    equal(centsToMoney(second), '2.64');
    equal(centsToMoney(first + second), '2.67');
  });

  it('multiplies arbitrary-precision decimal prices without rounding', () => {
    equal(amountToMoney(lineTotalAmount('10.567', '3')), '31.701');
    equal(amountToMoney(lineTotalAmount('10.123456', '3')), '30.370368');
    equal(
      amountToMoney(
        subtractAmounts(invoiceAmount('31.701'), invoiceAmount('0.501')),
      ),
      '31.20',
    );
    const tax = calculateItemTaxAmount(
      invoiceAmount('31.701'),
      '18.00',
      true,
      false,
      false,
    );
    equal(amountToMoney(tax.tax), '5.70618');
    equal(amountToMoney(tax.lineTotal), '37.40718');
    const inclusiveTax = calculateItemTaxAmount(
      invoiceAmount('10.50'),
      '5.00',
      true,
      true,
      false,
    );
    equal(amountToMoney(inclusiveTax.taxable), '10.00');
    equal(amountToMoney(inclusiveTax.tax), '0.50');
  });

  it('prices proportional sales against the configured product quantity', () => {
    equal(
      centsToMoney(configuredLineTotalCents('8.00', '250.000', '100.000')),
      '20.00',
    );
    equal(
      centsToMoney(configuredLineTotalCents('60.00', '250.000', '500.000')),
      '30.00',
    );
    equal(
      microsToUnitPrice(unitPriceMicros('60.00', '500.000')),
      '0.120000',
    );
    equal(
      centsToMoney(configuredLineTotalCents('10.00', '1.000', '3.000')),
      '3.33',
    );
  });

  it('derives configured pack prices from the saved base price and pack size', () => {
    equal(
      centsToMoney(
        configuredPackPriceCents('50.00', '500.000', '100.000')!,
      ),
      '250.00',
    );
    equal(
      centsToMoney(
        configuredPackPriceCents('120.00', '0.500', '1.000')!,
      ),
      '60.00',
    );
    equal(configuredPackPriceCents('50.00', '0.000', '100.000'), null);
  });

  it('calculates measurement quantities against the original sale portion', () => {
    const roses = {
      name: 'Roses',
      unit: 'g',
      sellingPrice: '10.00',
      sellingQuantity: '6.000',
      sellingUnits: [],
    };
    const sixGrams = calculateSellingUnitLine({
      product: roses,
      selectedUnit: 'gm',
      quantity: '6',
    });
    equal(sixGrams.unitPrice, '10.00');
    equal(sixGrams.lineTotalCents, 1000n);
    equal(sixGrams.stockQuantityMilli, 6000n);
    equal(sixGrams.priceBasisQuantity, '6.000');
    equal(sixGrams.priceBasisType, 'original_portion');

    const sixGramsAsKilograms = calculateSellingUnitLine({
      product: roses,
      selectedUnit: 'kg',
      quantity: '0.006',
    });
    equal(sixGramsAsKilograms.unitPrice, '10.00');
    equal(sixGramsAsKilograms.lineTotalCents, 1000n);
    equal(sixGramsAsKilograms.stockQuantityMilli, 6000n);
    equal(sixGramsAsKilograms.unitMeasurement, '1 kg');

    const oneKilogram = calculateSellingUnitLine({
      product: {
        ...roses,
        sellingUnits: [{ name: 'kg', packSize: '1000.000' }],
      },
      selectedUnit: 'kg',
      quantity: '1',
    });
    equal(oneKilogram.unitPrice, '10.00');
    equal(oneKilogram.lineTotalCents, 166667n);
    equal(oneKilogram.stockQuantityMilli, 1000000n);
    equal(oneKilogram.conversionFactor, '1000.000');
  });

  it('calculates actual original-unit quantities across all supported units', () => {
    const units = [
      'kg',
      'g',
      'litre',
      'ml',
      'piece',
      'packet',
      'boxes',
      'box',
      'bottle',
      'pai',
      'Can',
      'Bundle',
      'saram',
      'Bag',
    ];
    for (const unit of units) {
      const calculation = calculateSellingUnitLine({
        product: {
          name: `${unit} product`,
          unit,
          sellingPrice: '60.00',
          sellingQuantity: '6.000',
          sellingUnits: [],
        },
        selectedUnit: 'Original Unit',
        quantity: '12.000',
      });
      equal(calculation.lineTotalCents, 72000n, unit);
      equal(calculation.stockQuantityMilli, 72000n, unit);
    }
  });

  it('converts configured alternate-unit counts into actual stock quantities', () => {
    const calculation = calculateSellingUnitLine({
      product: {
        name: 'Boxed item',
        unit: 'piece',
        sellingPrice: '60.00',
        sellingQuantity: '6.000',
        sellingUnits: [
          { name: 'Carton', packSize: '24.000', price: '240.50' },
        ],
      },
      selectedUnit: 'Carton',
      quantity: '2.000',
    });
    equal(calculation.lineTotalCents, 48100n);
    equal(calculation.stockQuantityMilli, 48000n);
  });

  it('uses the exact configured metric conversions for litres and millilitres', () => {
    const oil = {
      name: 'Oil',
      unit: 'ml',
      sellingPrice: '20.00',
      sellingQuantity: '1000.000',
      sellingUnits: [{ name: 'litre', packSize: '1000.000' }],
    };
    const halfLitre = calculateSellingUnitLine({
      product: oil,
      selectedUnit: 'litre',
      quantity: '0.5',
    });
    equal(halfLitre.lineTotalCents, 1000n);
    equal(halfLitre.stockQuantityMilli, 500000n);
    equal(halfLitre.unitMeasurement, '1 litre');
  });

  it('uses configured count-unit prices and derives unpriced pack totals exactly', () => {
    const product = {
      name: 'Tea',
      unit: 'g',
      sellingPrice: '10.00',
      sellingQuantity: '6.000',
      sellingUnits: [
        { name: 'Packet', packSize: '6.000', price: '12.00' },
        { name: 'Box', packSize: '12.000' },
        { name: 'Bag', packSize: '6.000', price: '8.25' },
      ],
    };
    const packets = calculateSellingUnitLine({
      product,
      selectedUnit: 'Packet',
      quantity: '3',
    });
    equal(packets.unitPrice, '12.00');
    equal(packets.lineTotalCents, 3600n);
    equal(packets.stockQuantityMilli, 18000n);

    const boxes = calculateSellingUnitLine({
      product,
      selectedUnit: 'Box',
      quantity: '2',
    });
    equal(boxes.unitPrice, '10.00');
    equal(boxes.lineTotalCents, 4000n);
    equal(boxes.stockQuantityMilli, 24000n);

    const bags = calculateSellingUnitLine({
      product,
      selectedUnit: 'Bag',
      quantity: '2',
    });
    equal(bags.lineTotalCents, 1650n);
    equal(bags.priceBasisType, 'configured_unit');

    const defaultPacket = calculateSellingUnitLine({
      product: {
        name: 'Roses',
        unit: 'g',
        sellingPrice: '10.00',
        sellingQuantity: '6.000',
        sellingUnits: [],
      },
      selectedUnit: 'Packet',
      quantity: '1',
    });
    equal(defaultPacket.unitPrice, '10.00');
    equal(defaultPacket.lineTotalCents, 1000n);
    equal(defaultPacket.stockQuantityMilli, 6000n);
    equal(defaultPacket.packSize, '6.000');
  });

  it('preserves original portions and rejects incompatible implicit conversions', () => {
    const original = calculateSellingUnitLine({
      product: {
        name: 'Roses',
        unit: 'g',
        sellingPrice: '10.00',
        sellingQuantity: '6.000',
        sellingUnits: [],
      },
      selectedUnit: 'Original Unit',
      quantity: '1',
    });
    equal(original.unitPrice, '10.00');
    equal(original.lineTotalCents, 1000n);
    equal(original.stockQuantityMilli, 6000n);
    equal(original.unitMeasurement, '6 gm');
    equal(original.conversionFactor, '1.000');
    const twoOriginalPortions = calculateSellingUnitLine({
      product: {
        name: 'Roses',
        unit: 'g',
        sellingPrice: '10.00',
        sellingQuantity: '6.000',
        sellingUnits: [],
      },
      selectedUnit: 'Original Unit',
      quantity: '2',
    });
    equal(twoOriginalPortions.lineTotalCents, 2000n);
    equal(twoOriginalPortions.stockQuantityMilli, 12000n);
    const threeOriginalPortions = calculateSellingUnitLine({
      product: {
        name: 'Roses',
        unit: 'g',
        sellingPrice: '10.00',
        sellingQuantity: '6.000',
        sellingUnits: [],
      },
      selectedUnit: 'Original Unit',
      quantity: '3',
    });
    equal(threeOriginalPortions.lineTotalCents, 3000n);
    equal(threeOriginalPortions.stockQuantityMilli, 18000n);
    throws(
      () =>
        calculateSellingUnitLine({
          product: {
            name: 'Tea',
            unit: 'piece',
            sellingPrice: '5.00',
            sellingQuantity: '1.000',
            sellingUnits: [],
          },
          selectedUnit: 'gm',
          quantity: '1',
        }),
      /no matching gm stock conversion configured/,
    );
  });

  it('calculates exclusive/inclusive tax and splits intra/interstate GST exactly', () => {
    const disabled = calculateItemTax(10000n, '5.00', false, false, false);
    equal(disabled.taxableCents, 10000n);
    equal(disabled.taxCents, 0n);
    equal(disabled.lineTotalCents, 10000n);

    const exclusive = calculateItemTax(10000n, '5.00', true, false, false);
    equal(centsToMoney(exclusive.taxableCents), '100.00');
    equal(centsToMoney(exclusive.cgstCents), '2.50');
    equal(centsToMoney(exclusive.sgstCents), '2.50');
    equal(centsToMoney(exclusive.lineTotalCents), '105.00');

    const inclusive = calculateItemTax(10500n, '5.00', true, true, false);
    equal(centsToMoney(inclusive.taxableCents), '100.00');
    equal(centsToMoney(inclusive.taxCents), '5.00');

    const interstate = calculateItemTax(10000n, '18.00', true, false, true);
    equal(centsToMoney(interstate.igstCents), '18.00');
    equal(centsToMoney(interstate.cgstCents + interstate.sgstCents), '0.00');
    const rounding = calculateItemTax(1n, '5.00', true, false, false);
    equal(rounding.cgstCents + rounding.sgstCents, rounding.taxCents);
  });
});
