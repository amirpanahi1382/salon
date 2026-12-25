import { Test } from '@nestjs/testing';
import { MaintenanceModule } from './maintenance.module';
import { AppConfigService } from './infrastructure/config/app-config.service';
import { PrismaService } from './infrastructure/database/prisma.service';
import { ActivationReceiptRecoveryProcessor } from './activation/activation-receipt-recovery.processor';
import { VIP_OBJECT_STORAGE, VipSampleWorkRecoveryProcessor } from './vip/vip-sample-work-recovery.processor';
import { OutboxProcessor } from './outbox/outbox.processor';

it('starts only receipt and VIP maintenance without an outbox consumer', async () => {
  const module = await Test.createTestingModule({ imports: [MaintenanceModule] })
    .overrideProvider(AppConfigService).useValue({ values: {
      NODE_ENV: 'test', LOG_LEVEL: 'silent', API_REVISION: 'test',
      VIP_UPLOAD_RECOVERY_INTERVAL_MS: 60_000,
      ACTIVATION_RECEIPT_AUTOMATIC_CLEANUP_ENABLED: false,
    } })
    .overrideProvider(PrismaService).useValue({ client: {} })
    .overrideProvider(VIP_OBJECT_STORAGE).useValue({})
    .compile();
  try {
    await module.init();
    expect(module.get(ActivationReceiptRecoveryProcessor)).toBeInstanceOf(ActivationReceiptRecoveryProcessor);
    expect(module.get(VipSampleWorkRecoveryProcessor)).toBeInstanceOf(VipSampleWorkRecoveryProcessor);
    expect(() => module.get(OutboxProcessor)).toThrow();
  } finally {
    await module.close();
  }
});
