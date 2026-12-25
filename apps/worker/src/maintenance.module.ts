import { Module } from '@nestjs/common';
import { S3CompatibleObjectStorage } from '@salon/object-storage';
import { AppConfigModule } from './infrastructure/config/app-config.module';
import { AppConfigService } from './infrastructure/config/app-config.service';
import { DatabaseModule } from './infrastructure/database/database.module';
import { ActivationReceiptRecoveryProcessor } from './activation/activation-receipt-recovery.processor';
import { VIP_OBJECT_STORAGE, VipSampleWorkRecoveryProcessor } from './vip/vip-sample-work-recovery.processor';

@Module({
  imports: [AppConfigModule, DatabaseModule],
  providers: [
    ActivationReceiptRecoveryProcessor,
    {
      provide: VIP_OBJECT_STORAGE,
      inject: [AppConfigService],
      useFactory: (config: AppConfigService) => new S3CompatibleObjectStorage(config.values),
    },
    VipSampleWorkRecoveryProcessor,
  ],
})
export class MaintenanceModule {}
