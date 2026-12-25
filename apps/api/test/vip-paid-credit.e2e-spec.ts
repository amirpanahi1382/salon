import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import * as argon2 from 'argon2';
import { randomUUID } from 'node:crypto';
import sharp from 'sharp';
import request from 'supertest';
import { createId } from '@salon/shared';
import { AppModule } from '../src/app.module';
import { PrismaService } from '../src/infrastructure/database/prisma.service';
import { HttpExceptionFilter } from '../src/infrastructure/http/http-exception.filter';
import { provisionSalonOwner } from '../src/auth/provision-salon-owner';
import { createPlatformAdminSession, createProductOwnerSession } from './support/phone-account';
import { OBJECT_STORAGE } from '../src/infrastructure/storage/object-storage';
import { BANK_TRANSFER_ATTESTATION } from '../src/activation/payment-instructions';
import { VipRepository } from '../src/vip/vip.repository';
const url = process.env.PAID_CREDIT_DISPOSABLE_DATABASE_URL;
const enabled = url && url === process.env.DATABASE_URL && new URL(url).hostname === '127.0.0.1' && new URL(url).pathname === '/salon_activation_paid_check';
(enabled ? describe : describe.skip)('paid VIP credits', () => {
 let app: INestApplication;
 let prisma: PrismaService;
 const password = 'paid-credit-test-password';
 const national = nationalId('001354241');
 beforeAll(async () => {
  const objects = new Map<string, {body: Buffer; contentType: string}>();
  const moduleRef = await Test.createTestingModule({imports: [AppModule]}).overrideProvider(OBJECT_STORAGE).useValue({
    preparePutObject: (input: {key: string;body: Buffer;contentType: string}) => ({execute: async () => {objects.set(input.key, input);}}),
    getObject: async (key: string) => {const value=objects.get(key);if(!value)throw new Error('test object missing'); return value;},
    deleteObject: async () => {throw new Error('unexpected deletion');},
  }).compile();
  app=moduleRef.createNestApplication(); configure(app); await app.init(); prisma=app.get(PrismaService);
  const identity=await prisma.client.$queryRaw<Array<{name:string;comment:string}>>`SELECT current_database() AS name, shobj_description((SELECT oid FROM pg_database WHERE datname=current_database()),'pg_database') AS comment`;
  expect(identity[0]).toEqual({name:'salon_activation_paid_check',comment:'paid-credit-disposable:check'});
 });
 afterAll(async()=>{if(app)await app.close();});
 it('credits each approved receipt once, supports product repurchase and keeps tenant balances separate',async()=>{
  const admin=await platformAdmin();
  await request(app.getHttpServer()).post('/admin/agreements/versions/publish').set('Authorization',`Bearer ${admin.token}`).expect(res => {expect([201,409]).toContain(res.status);});
  const owner=await acceptOwner(admin.token);
  const repo=app.get(VipRepository);
  expect(await repo.purchasedCredits(prisma.client,owner.salonId)).toBe(0);
  async function buy(token:string,seed:number){
   const uploaded=await request(app.getHttpServer()).post('/activation/receipts').set('Authorization',`Bearer ${token}`).attach('file',await receiptJpeg(seed),'receipt.jpg').expect(201);
   const receiptId=uploaded.body.receiptId;
   await request(app.getHttpServer()).post(`/activation/receipts/${receiptId}/submit`).set('Authorization',`Bearer ${token}`).set('Idempotency-Key',randomUUID()).expect(201);
   const key=randomUUID();
   for(let i=0;i<2;i++) await request(app.getHttpServer()).post(`/admin/activation-receipts/${receiptId}/approve`).set('Authorization',`Bearer ${admin.token}`).set('Idempotency-Key',key).send({bankAttestation:BANK_TRANSFER_ATTESTATION}).expect(201);
  }
  await buy(owner.token,1);
  expect(await repo.purchasedCredits(prisma.client,owner.salonId)).toBe(500);
  const product=await login(owner.phone);
  await request(app.getHttpServer()).post('/admin/vip/entitlements').set('Authorization',`Bearer ${admin.token}`).set('Idempotency-Key',randomUUID()).send({salonId:owner.salonId}).expect(201);
  let listSerial = 0;
  const requestIds: string[] = [];
  async function list(){
    listSerial++;
    const id=createId();
    await prisma.client.vipTargetList.create({data:{id,name:'VIP-03-99',status:'ACTIVE',contactCount:100,regionCode:'03',catalogMembership:'ORIGINAL_TEHRAN',createdByAdminId:admin.id,updatedAt:new Date()}});
    await prisma.client.vipTargetContact.createMany({data:Array.from({length:100},(_,i)=>({id:createId(),listId:id,sortOrder:i+1,phoneNumber:'0917'+String(listSerial).padStart(3,'0')+String(i).padStart(4,'0')}))});
    return id;
  }

  for(let i=0;i<5;i++) {
    const created=await request(app.getHttpServer()).post('/vip/requests').set('Authorization',`Bearer ${product}`).set('Idempotency-Key',randomUUID()).send({listId:await list(),requestedCount:100,geographicRange:'test'}).expect(201);
    await request(app.getHttpServer()).post(`/vip/requests/${created.body.id}/sample-works`).set('Authorization',`Bearer ${product}`).set('Idempotency-Key',randomUUID()).attach('file',await receiptJpeg(10+i),'sample.jpg').expect(201);
    const final=await request(app.getHttpServer()).post(`/vip/requests/${created.body.id}/submit`).set('Authorization',`Bearer ${product}`).set('Idempotency-Key',randomUUID()).expect(201);
    requestIds.push(created.body.id);
    const row=await prisma.client.vipRequest.findUniqueOrThrow({where:{id:created.body.id}});
    expect(row.submittedAt).not.toBeNull();
    // Moving creation beyond the old seven-day window must never restore paid credit.
    await prisma.client.vipRequest.update({where:{id:row.id},data:{createdAt:new Date(Date.now()-10*86400000)}});
    const cap=await request(app.getHttpServer()).get('/vip/capability').set('Authorization',`Bearer ${product}`).expect(200);
    expect(cap.body.remainingQuota).toBe(500-(i+1)*100);
    expect(cap.body.quotaWindowDays).toBe(0);
    const req=cap.body.inProgressRequests.find((x:{id:string})=>x.id===row.id);
    expect(new Date(req.fulfillmentDueAt).getTime()-new Date(req.submittedAt).getTime()).toBe(30*86400000);
  }
  await request(app.getHttpServer()).post('/vip/requests').set('Authorization',`Bearer ${product}`).set('Idempotency-Key',randomUUID()).send({listId:await list(),requestedCount:100,geographicRange:'test'}).expect(409);


  const firstId = requestIds[0]!;
  const originalRequest = await prisma.client.vipRequest.findUniqueOrThrow({where:{id:firstId}});
  await request(app.getHttpServer()).post(`/admin/vip/requests/${firstId}/dispatch-manual`).set('Authorization',`Bearer ${admin.token}`).set('Idempotency-Key',randomUUID()).expect(201);
  const before = await prisma.client.vipRequestRecipient.findFirstOrThrow({where:{vipRequestId:firstId},orderBy:{sortOrder:'asc'}});
  await request(app.getHttpServer()).post(`/admin/message-queue/${before.messageRequestId}/cancel`).set('Authorization',`Bearer ${admin.token}`).expect(201);
  const replacementRoute = `/admin/vip/outreach/requests/${firstId}/recipients/${before.id}/replace`;
  await request(app.getHttpServer()).post(replacementRoute).set('Authorization',`Bearer ${product}`).expect(403);
  const replaced = await Promise.all([0,1].map(()=>request(app.getHttpServer()).post(replacementRoute).set('Authorization',`Bearer ${admin.token}`).expect(201)));
  expect(replaced[0].body.recipientId).toBe(replaced[1].body.recipientId);
  const after = await prisma.client.vipRequestRecipient.findUniqueOrThrow({where:{id:before.id}});
  expect(after.phoneNumber).toBe(before.phoneNumber);
  expect(after.messageText).toBe(before.messageText);
  expect(after.messageRequestId).toBe(before.messageRequestId);
  expect(after.replacedByRecipientId).toBe(replaced[0].body.recipientId);
  const next=await prisma.client.vipRequestRecipient.findUniqueOrThrow({where:{id:after.replacedByRecipientId!}});
  expect(next.phoneNumber).not.toBe(before.phoneNumber);
  expect(await prisma.client.auditLog.count({where:{resourceId:next.id,action:'VIP_RECIPIENT_REPLACED'}})).toBe(1);
  await request(app.getHttpServer()).post(`/admin/message-queue/${next.messageRequestId}/mark-manual-sent`).set('Authorization',`Bearer ${admin.token}`).expect(201);
  const detail=await request(app.getHttpServer()).get(`/admin/vip/outreach/requests/${firstId}`).set('Authorization',`Bearer ${admin.token}`).expect(200);
  expect(detail.body.request.recipientCount).toBe(100);
  expect(detail.body.request.sentCount).toBe(1);
  expect(new Date(detail.body.request.fulfillmentDueAt).getTime()).toBe(originalRequest.submittedAt!.getTime()+30*86400000);
  const cap=await request(app.getHttpServer()).get('/vip/capability').set('Authorization',`Bearer ${product}`).expect(200);
  expect(cap.body.remainingQuota).toBe(0);
  expect(cap.body.usedQuota).toBe(500);
  await request(app.getHttpServer()).post(`/admin/vip/outreach/requests/${firstId}/recipients/${next.id}/replace`).set('Authorization',`Bearer ${admin.token}`).expect(409);
  const differentRequestRecipient=await prisma.client.vipRequestRecipient.findFirstOrThrow({where:{vipRequestId:requestIds[1]}});
  const unrelatedSource=await prisma.client.vipRequestRecipient.findFirstOrThrow({where:{vipRequestId:firstId,replacedByRecipientId:null,id:{not:next.id}}});
  await expect(prisma.client.vipRequestRecipient.update({where:{id:unrelatedSource.id},data:{replacedByRecipientId:differentRequestRecipient.id}})).rejects.toMatchObject({code:'P2003'});
  // When all old execution is terminal, replacement must safely reclaim its bounded slot.
  await prisma.client.messageRequest.updateMany({where:{vipRequestId:firstId,status:'QUEUED'},data:{status:'CANCELLED'}});
  await prisma.client.$transaction(tx=>repo.releaseResolvedRoundSlots(tx,new Date(),originalRequest.listId));
  expect(await prisma.client.vipListRoundSlot.findUnique({where:{vipRequestId:firstId}})).toBeNull();
  const terminal=await prisma.client.vipRequestRecipient.findFirstOrThrow({where:{vipRequestId:firstId,replacedByRecipientId:null,messageRequest:{status:'CANCELLED'}}});
  const blockers: string[]=[];
  for(let i=0;i<3;i++) {
    const blocker=await acceptOwner(admin.token); await buy(blocker.token,40+i);
    const blockerToken=await login(blocker.phone);
    const reserved=await request(app.getHttpServer()).post('/vip/requests').set('Authorization',`Bearer ${blockerToken}`).set('Idempotency-Key',randomUUID()).send({listId:originalRequest.listId,requestedCount:100,geographicRange:'test'}).expect(201);
    blockers.push(reserved.body.id);
  }
  await request(app.getHttpServer()).post(`/admin/vip/outreach/requests/${firstId}/recipients/${terminal.id}/replace`).set('Authorization',`Bearer ${admin.token}`).expect(409);
  expect((await prisma.client.vipRequestRecipient.findUniqueOrThrow({where:{id:terminal.id}})).replacedByRecipientId).toBeNull();
  await prisma.client.vipRequest.updateMany({where:{id:{in:blockers}},data:{reservedUntil:new Date(Date.now()-1000)}});
  await prisma.client.$transaction(tx=>repo.expireStaleReservations(new Date(),tx,{mode:'platform',limit:50}));
  await request(app.getHttpServer()).post(`/admin/vip/outreach/requests/${firstId}/recipients/${terminal.id}/replace`).set('Authorization',`Bearer ${admin.token}`).expect(201);
  expect(await prisma.client.vipListRoundSlot.count({where:{vipRequestId:firstId}})).toBe(1);

  const preview=await request(app.getHttpServer()).post('/agreement/presentations').set('Authorization',`Bearer ${product}`).send({fullName:'نرگس رضایی',nationalId:national,salonName:'سالن قرارداد',phone:owner.phone}).expect(201);
  const accepted=await request(app.getHttpServer()).post('/agreement/acceptance').set('Authorization',`Bearer ${product}`).set('Idempotency-Key',randomUUID()).send({presentationId:preview.body.presentationId,accepted:true}).expect(201);
  expect(accepted.body.accessState).toBe('PRODUCT');
  expect(accepted.body.versionKey).toBe('CONTRACT_V2');
  await buy(product,2);
  expect(await repo.purchasedCredits(prisma.client,owner.salonId)).toBe(1000);
  const other=await acceptOwner(admin.token);
  expect(await repo.purchasedCredits(prisma.client,other.salonId)).toBe(0);
 });
  async function acceptOwner(adminToken: string) {
    const owner = await phoneOwner();
    const token = await login(owner.phone);
    const presented = await request(app.getHttpServer())
      .post('/agreement/presentations')
      .set('Authorization', `Bearer ${token}`)
      .send({
        fullName: 'نرگس رضایی',
        nationalId: national,
        salonName: 'سالن قرارداد',
        phone: owner.phone,
      })
      .expect(201);
    await request(app.getHttpServer())
      .post('/agreement/acceptance')
      .set('Authorization', `Bearer ${token}`)
      .set('Idempotency-Key', `accept-${randomUUID()}`)
      .send({ presentationId: presented.body.presentationId, accepted: true })
      .expect(201);
    void adminToken;
    return { ...owner, token };
  }

  async function phoneOwner() {
    const phone = `0912${Math.floor(Math.random() * 1_000_0000).toString().padStart(7, '0')}`;
    const salonId = createId();
    const userId = createId();
    const passwordHash = await argon2.hash(password, { type: argon2.argon2id });
    await prisma.client.$transaction(async (tx) => {
      await provisionSalonOwner(tx, {
        salonId,
        userId,
        salonName: 'سالن قرارداد',
        ownerName: 'نرگس رضایی',
        passwordHash,
        email: null,
        phone,
        accessState: 'AWAITING_AGREEMENT',
        additionalUsersAllowed: false,
        now: new Date(),
      });
      await tx.phoneOwnerCompletion.create({
        data: {
          id: createId(),
          idempotencyKey: `completion-${randomUUID()}`,
          requestHash: 'a'.repeat(64),
          salonId,
          userId,
        },
      });
    });
    return { phone, salonId, userId };
  }

  async function login(phone: string) {
    const response = await request(app.getHttpServer())
      .post('/auth/login/phone')
      .send({ phone, password })
      .expect(201);
    return response.body.accessToken as string;
  }

  async function legacyOwner() {
    const session = await createProductOwnerSession(prisma.client, app.getHttpServer(), {
      salonName: 'Legacy Salon',
      ownerName: 'Legacy Owner',
      password,
    });
    return { token: session.accessToken, salonId: session.salonId };
  }

  async function platformAdmin() {
    const admin = await createPlatformAdminSession(prisma.client, app.getHttpServer(), {
      name: 'Activation Operator',
      password,
    });
    return { id: admin.adminId, token: admin.accessToken };
  }
});
async function receiptJpeg(seed: number): Promise<Buffer> {
  return sharp({
    create: {
      width: 8,
      height: 8,
      channels: 3,
      background: { r: (seed * 17) & 255, g: (seed * 29) & 255, b: (seed * 43) & 255 },
    },
  }).jpeg().toBuffer();
}

function nationalId(base9: string): string {
  let sum = 0;
  for (let index = 0; index < 9; index += 1) {
    sum += Number(base9[index]) * (10 - index);
  }
  const remainder = sum % 11;
  const check = remainder < 2 ? remainder : 11 - remainder;
  return `${base9}${check}`;
}

function configure(nest: INestApplication): void {
  nest.useGlobalPipes(
    new ValidationPipe({ whitelist: true, forbidNonWhitelisted: true, transform: true }),
  );
  nest.useGlobalFilters(new HttpExceptionFilter());
}
