import { Prisma } from '@salon/database';
import { GetActivationStatusUseCase } from './activation.use-cases';

const principal = {
  role: 'OWNER',
  sessionScope: 'onboarding',
  accessState: 'AWAITING_PAYMENT',
  tenantId: 'salon-1',
  userId: 'owner-1',
} as const;

describe('activation status reads', () => {
  it('returns the latest stored receipt and rejection without loading receipt history', async () => {
    const receiptFindFirst = jest.fn(async ({ where }: { where: { phase: string } }) => {
      if (where.phase === 'STORED') return { id: 'stored-latest' };
      if (where.phase === 'REJECTED') return { rejectionReason: 'Previous image was unclear' };
      return null;
    });
    const receiptFindMany = jest.fn(() => { throw new Error('receipt history must not be loaded'); });
    const prisma = {
      client: {
        salon: { findFirst: jest.fn().mockResolvedValue({ id: 'salon-1' }) },
        agreementAcceptance: {
          findFirst: jest.fn().mockResolvedValue({
            id: 'acceptance-1',
            versionId: 'version-1',
            amountIrr: new Prisma.Decimal('50000000.00'),
            version: {
              id: 'version-1',
              versionKey: 'CONTRACT_V1',
              amountIrr: new Prisma.Decimal('50000000.00'),
            },
          }),
        },
        activationReceipt: { findFirst: receiptFindFirst, findMany: receiptFindMany },
      },
    };
    const useCase = new GetActivationStatusUseCase(
      prisma as never,
      { values: { MANUAL_TRANSFER_ENABLED: true } } as never,
    );

    const status = await useCase.execute(principal as never);

    expect(status).toMatchObject({
      phase: 'AWAITING_RECEIPT',
      receiptReady: true,
      receiptId: 'stored-latest',
      rejectionReason: 'Previous image was unclear',
    });
    expect(receiptFindMany).not.toHaveBeenCalled();
    expect(receiptFindFirst).toHaveBeenCalledTimes(3);
    for (const [query] of receiptFindFirst.mock.calls) {
      expect(query.where).toMatchObject({ salonId: 'salon-1', userId: 'owner-1' });
      expect(query).toHaveProperty('orderBy');
    }
  });
});
