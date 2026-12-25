import { randomUUID } from 'node:crypto';
import type { INestApplication } from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';
import sharp from 'sharp';
import request from 'supertest';
import { PrismaService } from '../../src/infrastructure/database/prisma.service';
import { BANK_TRANSFER_ATTESTATION } from '../../src/activation/payment-instructions';

/** A paid fixture uses the same agreement, image verification and approval HTTP path. */
export async function fundVipTestSalon(app: INestApplication, salonId: string, adminToken: string) {
  const prisma = app.get(PrismaService);
  const identity = await prisma.client.$queryRaw<Array<{ name: string }>>`SELECT current_database() AS name`;
  if (!/^salon_vip_[a-z0-9_]+$/.test(identity[0]?.name ?? '')) throw new Error('Funding fixture requires a disposable VIP database');
  if (await prisma.client.activationReceipt.count({ where: { salonId, phase: 'APPROVED' } })) return;
  const owner = await prisma.client.user.findFirstOrThrow({ where: { salonId, role: 'OWNER' } });
  await prisma.client.salon.update({ where: { id: salonId }, data: { additionalUsersAllowed: false } });
  const token = await app.get(JwtService).signAsync({sub:owner.id,tid:salonId,role:owner.role,ver:owner.credentialsVersion}, {jwtid:randomUUID()});
  const http=app.getHttpServer();
  await request(http).post('/admin/agreements/versions/publish').set('Authorization',`Bearer ${adminToken}`).expect(res=>{if(![201,409].includes(res.status))throw new Error(`Fixture publish failed (${res.status})`);});
  const fields={fullName:'نرگس رضایی',nationalId:'0013542419',salonName:'سالن آزمون',phone:owner.phone};
  // Use the canonical Iranian checksum for this synthetic identity.
  const base='001354241';let sum=0;for(let i=0;i<9;i++)sum+=Number(base[i])*(10-i);const rem=sum%11;
  fields.nationalId=base+String(rem<2?rem:11-rem);
  const preview=await request(http).post('/agreement/presentations').set('Authorization',`Bearer ${token}`).send(fields).expect(201);
  await request(http).post('/agreement/acceptance').set('Authorization',`Bearer ${token}`).set('Idempotency-Key',randomUUID()).send({presentationId:preview.body.presentationId,accepted:true}).expect(201);
  const image=await sharp({create:{width:8,height:8,channels:3,background:{r:1,g:2,b:3}}}).jpeg().toBuffer();
  const uploaded=await request(http).post('/activation/receipts').set('Authorization',`Bearer ${token}`).attach('file',image,'fixture.jpg').expect(201);
  await request(http).post(`/activation/receipts/${uploaded.body.receiptId}/submit`).set('Authorization',`Bearer ${token}`).set('Idempotency-Key',randomUUID()).expect(201);
  await request(http).post(`/admin/activation-receipts/${uploaded.body.receiptId}/approve`).set('Authorization',`Bearer ${adminToken}`).set('Idempotency-Key',randomUUID()).send({bankAttestation:BANK_TRANSFER_ATTESTATION}).expect(201);
}
