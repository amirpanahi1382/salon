import { VipRepository } from './vip.repository';
import { vipRequestOccupyingSql } from './vip-list-request-counts';
import { Injectable } from '@nestjs/common';
import { ConflictError, NotFoundError, DOMAIN_EVENT_TYPES, createId, renderVipMessageTemplate, parseVipConfirmedOffer, messageBusinessDateValue, type PlatformAdminPrincipal } from '@salon/shared';
import { PrismaService } from '../infrastructure/database/prisma.service';
import { lockPlatformMessagePhone } from '@salon/database';

/** A replacement consumes the same fulfillment slot and retains its original deadline. */
@Injectable()
export class ReplaceVipRecipientUseCase {
  constructor(private readonly prisma: PrismaService, private readonly vip: VipRepository) {}

  async execute(admin: PlatformAdminPrincipal, requestId: string, recipientId: string) {
    return this.prisma.client.$transaction(async tx => {
      const identity = await tx.vipRequest.findUnique({ where: { id: requestId }, select: { listId: true } });
      if (!identity) throw new NotFoundError();
      await tx.$queryRaw`SELECT id FROM vip_target_lists WHERE id = ${identity.listId}::uuid FOR UPDATE`;
      await tx.$queryRaw`SELECT id FROM vip_requests WHERE id = ${requestId}::uuid FOR UPDATE`;
      const request = await tx.vipRequest.findUnique({ where: { id: requestId }, include: { list: true } });
      const previous = await tx.vipRequestRecipient.findFirst({ where: { id: recipientId, vipRequestId: requestId } });
      if (!request || !previous) throw new NotFoundError();
      if (previous.replacedByRecipientId) return { recipientId: previous.replacedByRecipientId, replayed: true };
      if (!request.submittedAt || !['SUBMITTED', 'MANUAL_QUEUED', 'BALE_NOT_IMPLEMENTED'].includes(request.status)) {
        throw new ConflictError('این درخواست قابل جایگزینی نیست.');
      }
      // Pending work remains pending. Substitution is only for terminal failures/skips.
      const oldMessage = previous.messageRequestId
        ? await tx.messageRequest.findUnique({ where: { id: previous.messageRequestId }, include: { deliveries: true } }) : null;
      const stop = await tx.messageGlobalStopOutcome.findFirst({ where: { vipRequestRecipientId: recipientId } });
      if (!stop && !['FAILED', 'CANCELLED'].includes(oldMessage?.status ?? '')) {
        throw new ConflictError('این گیرنده قابل جایگزینی نیست.');
      }
      if (await tx.visitIntention.count({ where: { vipRequestRecipientId: recipientId } })) {
        throw new ConflictError('این گیرنده سابقهٔ پیگیری دارد.');
      }
      const candidates = await tx.$queryRaw<Array<{ id: string; displayName: string | null; phoneNumber: string }>>`
        SELECT c.id, c.display_name AS "displayName", c.phone_number AS "phoneNumber"
        FROM vip_target_contacts c JOIN vip_target_lists l ON l.id = c.list_id
        WHERE l.region_code = ${request.list.regionCode}
          AND l.catalog_membership = 'ORIGINAL_TEHRAN'
          AND l.status IN ('ACTIVE', 'IN_USE')
          AND c.phone_number ~ '^09[0-9]{9}$'
          AND NOT EXISTS (SELECT 1 FROM vip_request_recipients used WHERE used.vip_request_id = ${requestId}::uuid AND used.phone_number = c.phone_number)
          AND NOT EXISTS (SELECT 1 FROM platform_message_stops s WHERE s.phone_number = c.phone_number AND s.active)
        ORDER BY l.id, c.sort_order, c.id LIMIT 1
      `;
      const next = candidates[0];
      if (!next) throw new ConflictError('مخاطب جایگزین موجود نیست.');
      for (const phone of [...new Set([previous.phoneNumber, next.phoneNumber])].sort()) await lockPlatformMessagePhone(tx, phone);
      if (await tx.platformMessageStop.findFirst({ where: { phoneNumber: next.phoneNumber, active: true } })) {
        throw new ConflictError('مخاطب جایگزین تغییر کرد. دوباره تلاش کنید.');
      }
      if (oldMessage) {
        await tx.$queryRaw`SELECT id FROM message_requests WHERE id = ${oldMessage.id}::uuid FOR UPDATE`;
        await tx.$queryRaw`SELECT id FROM message_deliveries WHERE message_request_id = ${oldMessage.id}::uuid FOR UPDATE`;
        const live = await tx.messageRequest.findUniqueOrThrow({ where: { id: oldMessage.id }, include: { deliveries: true } });
        if (live.status === 'SENT' || live.deliveries.some(d => d.status === 'SENT' || d.status === 'PENDING' || d.status === 'PROCESSING')) {
          throw new ConflictError('ارسال این گیرنده هنوز بسته نشده است.');
        }
        if (!stop && !['FAILED', 'CANCELLED'].includes(live.status)) throw new ConflictError('وضعیت ارسال تغییر کرد.');
        if (!['FAILED', 'CANCELLED'].includes(live.status)) {
          await tx.messageRequest.update({ where: { id: live.id }, data: { status: 'CANCELLED' } });
        }
      }
      const now = new Date();
      await this.vip.releaseResolvedRoundSlots(tx, now, request.listId);
      const others = await tx.$queryRaw<Array<{ id: string }>>`
        SELECT r.id FROM vip_requests r
        WHERE r.list_id = ${request.listId}::uuid AND r.salon_id = ${request.salonId}::uuid
          AND r.id <> ${requestId}::uuid AND ${vipRequestOccupyingSql('r', now)} LIMIT 1
      `;
      if (others.length) throw new ConflictError('درخواست دیگر این لیست در جریان است.');
      const existingSlot = await tx.vipListRoundSlot.findUnique({ where: { vipRequestId: requestId } });
      if (!existingSlot) {
        const slots = await tx.vipListRoundSlot.findMany({ where: { listId: request.listId, reservationRound: request.reservationRound }, select: { slotNo: true } });
        const slotNo = [1,2,3].find(n => !slots.some(s => s.slotNo === n));
        if (!slotNo) throw new ConflictError('ظرفیت لیست تکمیل است.');
        await tx.vipListRoundSlot.create({ data: { listId: request.listId, reservationRound: request.reservationRound, salonId: request.salonId, vipRequestId: requestId, slotNo } });
      }

      await tx.$executeRaw`
        UPDATE vip_target_lists SET status = 'IN_USE', reserved_by_salon_id = ${request.salonId}::uuid,
          reserved_at = ${now}, updated_at = ${now}
        WHERE id = ${request.listId}::uuid AND reservation_round = ${request.reservationRound}
          AND status IN ('ACTIVE', 'IN_USE')
      `;
      const id = createId();
      const messageId = createId();
      const max = await tx.vipRequestRecipient.aggregate({ where: { vipRequestId: requestId }, _max: { sortOrder: true } });
      const messageText = renderVipMessageTemplate(next.displayName, request.geographicRange,
        parseVipConfirmedOffer(request.discountKind, request.discountAmount == null ? null : String(request.discountAmount)));
      await tx.messageRequest.create({ data: {
        id: messageId, salonId: request.salonId, createdByUserId: request.createdByUserId,
        vipRequestId: requestId, recipientDisplayName: next.displayName, recipientPhoneNumber: next.phoneNumber,
        messageText, requestedAt: now, messageBusinessDate: messageBusinessDateValue(now),
        countsTowardDailyLimit: false, status: 'QUEUED', updatedAt: now,
      } });
      await tx.vipRequestRecipient.create({ data: {
        id, vipRequestId: requestId, salonId: request.salonId, sortOrder: (max._max.sortOrder ?? 0) + 1,
        sourceContactId: next.id, displayName: next.displayName, phoneNumber: next.phoneNumber,
        messageText, messageRequestId: messageId,
      } });
      await tx.vipRequestRecipient.update({ where: { id: recipientId }, data: { replacedByRecipientId: id } });
      await tx.vipRequest.update({ where: { id: requestId }, data: { updatedAt: now } });
      // Manual VIP work is handled by the admin queue, without automatic provider dispatch.
      await tx.outboxEvent.create({ data: {
        id: createId(), tenantId: request.salonId, eventType: DOMAIN_EVENT_TYPES.MessageRequested,
        payload: { messageRequestId: messageId, salonId: request.salonId, vipRequestId: requestId },
      } });
      await tx.auditLog.create({ data: {
        id: createId(), tenantId: request.salonId, actorId: admin.adminId, action: 'VIP_RECIPIENT_REPLACED',
        resource: 'vip_request_recipient', resourceId: id, result: 'SUCCESS',
        metadata: { vipRequestId: requestId, previousRecipientId: recipientId, replacementRecipientId: id },
      } });
      return { recipientId: id, replayed: false };
    });
  }
}
